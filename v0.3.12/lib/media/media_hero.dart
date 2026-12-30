import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/gif_handoff.dart';
import 'package:tweaxy/app/forum_scope.dart';

/// Identity belongs to the mounted media instance, not its post ID. The
/// same identity can be forwarded to its detail route, but unrelated retained
/// lists never share a Hero. A route whose image changes gets a new identity.
class PhotoHeroTag {
  PhotoHeroTag(this.source) : thumbnail = source;
  final ImageProvider source;
  ImageProvider thumbnail;
  double? naturalAspect;
  GifFrameHandoff? gifHandoff;
  // The thumbnail and detail share an identity, but only the mounted
  // thumbnail writes the inline source. No image is cloned until a tap.
  final inlineGif = GifCaptureController();
  GifFrameHandoff? detailGif;
}

/// Only a genuinely visible feed image should fly into a detail page. If the
/// user's tap was on the text of a tile whose image is below the viewport,
/// use the normal navigation transition instead of animating from off-screen.
bool photoAnchorVisible(BuildContext? context) {
  final box = context?.findRenderObject();
  if (context == null ||
      box is! RenderBox ||
      !box.attached ||
      !box.hasSize ||
      box.size.isEmpty)
    return false;
  final view = View.of(context);
  var clip = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(null),
    box.paintBounds,
  );
  if (!rect.isFinite || rect.isEmpty) return false;
  RenderObject? ancestor = box.parent;
  while (ancestor != null) {
    if (ancestor is RenderAbstractViewport || ancestor is RenderClipRect) {
      clip = clip.intersect(
        MatrixUtils.transformRect(
          ancestor.getTransformTo(null),
          ancestor.paintBounds,
        ),
      );
    }
    ancestor = ancestor.parent;
  }
  final visible = rect.intersect(clip);
  return !visible.isEmpty &&
      visible.width * visible.height >= rect.width * rect.height * .20;
}

/// A flight lives in the Navigator overlay, outside its original retained
/// tab. Capture a real store and exact post/source permission, not a stale
/// ImageProvider or a BuildContext that may be deactivated in flight.
class MediaPhotoAuthority {
  const MediaPhotoAuthority(this.changes, this.permits);
  final Listenable changes;
  final bool Function() permits;
}

MediaPhotoAuthority? publicPostPhotoAuthority(
  BuildContext context,
  String postId,
  String source,
) {
  final owner = context.getInheritedWidgetOfExactType<ForumScope>()?.store;
  if (owner == null) return null;
  final session = owner.campusSession;
  return MediaPhotoAuthority(
    owner,
    () =>
        identical(owner.campusSession, session) &&
        !owner.hidden.contains(postId) &&
        (owner.postById(postId)?.images.contains(source) ?? false),
  );
}

/// Endpoint metadata is read from the *actual* two Hero widgets. This works
/// for feed→detail (cover→cover), detail→viewer (cover→contain) and return,
/// without guessing the destination's shape from the direction of travel.
class MediaPhotoEndpoint extends StatelessWidget {
  const MediaPhotoEndpoint({
    super.key,
    required this.provider,
    required this.fit,
    required this.radius,
    required this.child,
    this.alignment = Alignment.center,
    this.access,
    this.capture,
    this.authority,
  });
  final ValueListenable<bool>? access;
  final GifCaptureController? capture;
  final MediaPhotoAuthority? authority;
  final ImageProvider provider;
  final BoxFit fit;
  final Alignment alignment;
  final double radius;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

MediaPhotoEndpoint? _endpoint(BuildContext context) {
  final hero = context.widget;
  return hero is Hero && hero.child is MediaPhotoEndpoint
      ? hero.child as MediaPhotoEndpoint
      : null;
}

Widget mediaPhotoShuttle(
  BuildContext context,
  Animation<double> amount,
  HeroFlightDirection direction,
  BuildContext from,
  BuildContext to,
) {
  // Flutter supplies progress 0→1 when pushing and 1→0 when popping. The
  // lower route's bounded provider remains constant for the whole flight.
  final lower = _endpoint(direction == HeroFlightDirection.push ? from : to);
  final upper = _endpoint(direction == HeroFlightDirection.push ? to : from);
  final photo = lower?.provider ?? upper?.provider;
  if (photo == null) return const SizedBox.expand();
  final tag = (from.widget as Hero).tag;
  final handoff = tag is PhotoHeroTag ? tag.gifHandoff ?? tag.detailGif : null;
  final flight = _PhotoFlight(
    // During actual shared opening, draw the same authorized source frame
    // rather than starting a second independent GIF ImageStream.
    seed: handoff?.claimed == true && handoff?.value != null ? handoff : null,
    returning: direction == HeroFlightDirection.pop ? lower?.capture : null,
    provider: photo,
    amount: amount,
    lowerFit: lower?.fit ?? BoxFit.cover,
    upperFit: upper?.fit ?? BoxFit.contain,
    lowerAlignment: lower?.alignment ?? Alignment.center,
    upperAlignment: upper?.alignment ?? Alignment.center,
    lowerRadius: lower?.radius ?? 0,
    upperRadius: upper?.radius ?? 0,
  );
  final accesses = [
    lower?.access,
    upper?.access,
  ].whereType<ValueListenable<bool>>().toList();
  final authorities = [
    lower?.authority,
    upper?.authority,
  ].whereType<MediaPhotoAuthority>().toList();
  final signals = <Listenable>{
    ...accesses,
    ...authorities.map((a) => a.changes),
  };
  if (signals.isEmpty) return flight;
  // Store revocation must win even while the two route endpoints are
  // placeholders and ordinary retained-tab subscriptions are paused. Once
  // revoked, the old flying decoder is removed rather than faded away or
  // revived from its cached pixels if a pending local operation rolls back.
  bool revoked = false;
  return ListenableBuilder(
    listenable: Listenable.merge(signals.toList()),
    builder: (_, child) {
      if (!revoked) {
        try {
          revoked =
              !accesses.every((access) => access.value) ||
              !authorities.every((authority) => authority.permits());
        } catch (_) {
          revoked = true;
        }
      }
      return revoked ? const ColoredBox(color: Colors.black) : child!;
    },
    child: flight,
  );
}

/// The flight uses one fixed, bounded source provider and a paint-only crop.
/// It never asks the image cache for a newly sized decode on animation frames.
class MediaPhotoAnchor extends StatefulWidget {
  const MediaPhotoAnchor({
    super.key,
    required this.image,
    required this.radius,
    required this.onOpen,
    required this.child,
    this.maxHeight,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.adaptiveContainBuilder,
    this.sharedTag,
    this.seedThumbnail = false,
    this.captureNaturalAspect = true,
    this.authority,
  });

  final ImageProvider image;
  final double radius;
  final ValueChanged<Object> onOpen;
  final Widget child;
  final double? maxHeight;
  final BoxFit fit;
  final Alignment alignment;

  /// Optional fixed-height, true-aspect still photo preview. Uses the same
  /// bounded cache provider in the Hero and the actual visible child.
  final Widget Function(
    ImageProvider provider,
    Alignment alignment,
    Size fitted,
  )?
  adaptiveContainBuilder;
  final PhotoHeroTag? sharedTag;
  final bool seedThumbnail;

  /// An already-known header geometry (including pending local GIF metadata)
  /// avoids resolving a second ImageStream solely for layout.
  final bool captureNaturalAspect;
  final MediaPhotoAuthority? authority;

  @override
  State<MediaPhotoAnchor> createState() => _MediaPhotoAnchorState();
}

class _MediaPhotoAnchorState extends State<MediaPhotoAnchor> {
  late PhotoHeroTag _ownedTag = PhotoHeroTag(widget.image);
  final _gifCapture = GifCaptureController();
  ImageStream? _aspectStream;
  ImageStreamListener? _aspectListener;
  ImageProvider? _observing;

  void _stopAspect() {
    final listener = _aspectListener;
    if (listener != null) _aspectStream?.removeListener(listener);
    _aspectStream = null;
    _aspectListener = null;
  }

  // Reuse the exact bounded thumbnail cache key to obtain its intrinsic aspect.
  // Remove the extra listener immediately after the first frame; it doesn't
  // hold another decoded image live or decode at a second size.
  void _captureAspect(
    BuildContext context,
    ImageProvider provider,
    PhotoHeroTag tag, {
    bool notifyGeometry = false,
  }) {
    if (tag.naturalAspect != null || _observing == provider) return;
    _stopAspect();
    _observing = provider;
    final stream = provider.resolve(createLocalImageConfiguration(context));
    _aspectStream = stream;
    var attaching = true;
    final listener = ImageStreamListener((info, _) {
      if (mounted && info.image.height > 0) {
        tag.naturalAspect = info.image.width / info.image.height;
        // A synchronous cache hit is already inside the layout builder. An
        // asynchronous first actual frame notifies once before its paint.
        if (notifyGeometry && !attaching) setState(() {});
      }
      info.dispose();
      _stopAspect();
    }, onError: (_, __) => _stopAspect());
    _aspectListener = listener;
    stream.addListener(listener);
    attaching = false;
  }

  @override
  void didUpdateWidget(MediaPhotoAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image ||
        oldWidget.sharedTag != widget.sharedTag) {
      _stopAspect();
      _observing = null;
      if (oldWidget.image != widget.image)
        _ownedTag = PhotoHeroTag(widget.image);
    }
  }

  @override
  void dispose() {
    _stopAspect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final shared = widget.sharedTag;
      final tag = shared?.source == widget.image ? shared! : _ownedTag;
      final provider = BoundedPhotoProvider(
        widget.image,
        photoBudget(
          constraints.maxWidth,
          widget.maxHeight ?? constraints.maxHeight,
          MediaQuery.devicePixelRatioOf(context),
          fit: widget.fit,
        ),
      );
      if (widget.seedThumbnail) tag.thumbnail = provider;
      final capture = widget.seedThumbnail ? tag.inlineGif : _gifCapture;
      final adaptive = widget.adaptiveContainBuilder;
      final viewport = Size(
        constraints.maxWidth,
        widget.maxHeight ?? constraints.maxHeight,
      );
      final canAdapt =
          adaptive != null &&
          widget.fit == BoxFit.contain &&
          viewport.width.isFinite &&
          viewport.height.isFinite &&
          !viewport.isEmpty;
      if (canAdapt && tag.naturalAspect == null) {
        // The visible still-image child uses this exact provider, so this
        // listener shares its cache key/decoder, then immediately detaches.
        _captureAspect(context, provider, tag, notifyGeometry: true);
      }
      final actualAspect = tag.naturalAspect;
      final fitted =
          canAdapt &&
              actualAspect != null &&
              actualAspect.isFinite &&
              actualAspect > 0
          ? applyBoxFit(
              BoxFit.contain,
              Size(actualAspect, 1),
              viewport,
            ).destination
          : viewport;
      final alignment =
          canAdapt &&
              actualAspect != null &&
              fitted.width >= viewport.width * .70
          ? Alignment.centerLeft
          : widget.alignment;
      final actualChild = canAdapt
          ? adaptive(provider, alignment, fitted)
          : widget.child;
      if (!canAdapt &&
          widget.captureNaturalAspect &&
          shared != null &&
          tag.naturalAspect == null &&
          _observing != provider) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && photoAnchorVisible(context))
            _captureAspect(context, provider, tag);
        });
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          tag.thumbnail = provider;
          final captured = capture.capture();
          final seed = captured == null
              ? null
              : GifFrameHandoff(captured, anchor: capture);
          if (seed != null) tag.gifHandoff = seed;
          try {
            widget.onOpen(tag);
          } finally {
            // XImageViewer claims synchronously after its live permission
            // check. Any other callback or rejected open must not retain it.
            if (seed != null && !seed.claimed) {
              if (identical(tag.gifHandoff, seed)) tag.gifHandoff = null;
              seed.dispose();
            }
          }
        },
        child: HeroMode(
          enabled: !MediaQuery.disableAnimationsOf(context),
          child: Hero(
            tag: tag,
            transitionOnUserGestures: true,
            createRectTween: (begin, end) => RectTween(begin: begin, end: end),
            flightShuttleBuilder: mediaPhotoShuttle,
            child: MediaPhotoEndpoint(
              provider: provider,
              fit: widget.fit,
              alignment: alignment,
              radius: widget.radius,
              authority: widget.authority,
              capture: capture,
              child: GifCaptureScope(controller: capture, child: actualChild),
            ),
          ),
        ),
      );
    },
  );
}

/// A detail endpoint starts with the already-decoded inline photograph and
/// upgrades only after its route arrives. GaplessPlayback keeps those pixels
/// visible until the exact destination-size provider has delivered.
class MediaArrivalPhoto extends StatefulWidget {
  const MediaArrivalPhoto({
    super.key,
    required this.image,
    required this.preview,
    this.errorBuilder,
  });
  final ImageProvider image, preview;
  final ImageErrorWidgetBuilder? errorBuilder;
  @override
  State<MediaArrivalPhoto> createState() => _MediaArrivalPhotoState();
}

class _MediaArrivalPhotoState extends State<MediaArrivalPhoto> {
  Animation<double>? _route;
  bool _arrived = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (_route != route) {
      _route?.removeStatusListener(_changed);
      _route = route;
      route?.addStatusListener(_changed);
    }
    _arrived =
        _arrived ||
        route == null ||
        route.status == AnimationStatus.completed ||
        MediaQuery.disableAnimationsOf(context);
  }

  void _changed(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_arrived && mounted) {
      setState(() => _arrived = true);
    }
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: BoundedPhoto(
      image: _arrived ? widget.image : widget.preview,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: widget.errorBuilder,
    ),
  );
}

typedef PhotoFlightGeometry = ({Rect source, Rect destination});

/// Geometry only: interpolation between legal source crops, then a single
/// fitted destination. The photograph's pixels never stretch independently.
PhotoFlightGeometry photoFlightGeometry(
  Size input,
  Size size,
  double progress,
  BoxFit lowerFit,
  BoxFit upperFit, {
  Alignment lowerAlignment = Alignment.center,
  Alignment upperAlignment = Alignment.center,
}) {
  final t = progress.clamp(0.0, 1.0);
  final inputBounds = Offset.zero & input;
  final bounds = Offset.zero & size;
  final lower = applyBoxFit(lowerFit, input, size);
  final upper = applyBoxFit(upperFit, input, size);
  final source = Rect.lerp(
    lowerAlignment.inscribe(lower.source, inputBounds),
    upperAlignment.inscribe(upper.source, inputBounds),
    t,
  )!;
  final fitted = applyBoxFit(BoxFit.contain, source.size, size);
  return (
    source: source,
    destination: Alignment.lerp(
      lowerAlignment,
      upperAlignment,
      t,
    )!.inscribe(fitted.destination, bounds),
  );
}

class _PhotoFlight extends StatefulWidget {
  const _PhotoFlight({
    this.seed,
    this.returning,
    required this.provider,
    required this.amount,
    required this.lowerFit,
    required this.upperFit,
    required this.lowerAlignment,
    required this.upperAlignment,
    required this.lowerRadius,
    required this.upperRadius,
  });
  final GifFrameHandoff? seed;
  final GifCaptureController? returning;
  final ImageProvider provider;
  final Animation<double> amount;
  final BoxFit lowerFit, upperFit;
  final Alignment lowerAlignment, upperAlignment;
  final double lowerRadius, upperRadius;
  @override
  State<_PhotoFlight> createState() => _PhotoFlightState();
}

class _PhotoFlightState extends State<_PhotoFlight> {
  ImageStream? _stream;
  ImageInfo? _info;
  GifFrameHandoff? _returning;

  @override
  void initState() {
    super.initState();
    if (widget.seed != null) return;
    // Fly back to the actual retained frame. Opening a fresh ImageStream
    // here starts the animation at zero and races the destination decoder.
    final captured = widget.returning?.capture();
    if (captured != null) _returning = GifFrameHandoff(captured)..claim();
  }

  late final _listener = ImageStreamListener((info, sync) {
    if (!mounted) {
      info.dispose();
      return;
    }
    final previous = _info;
    setState(() => _info = info);
    previous?.dispose();
  }, onError: (_, __) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.seed != null || _returning != null) return;
    final next = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (_stream?.key == next.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _returning?.dispose();
    _info?.dispose();
    super.dispose();
  }

  Widget _paint(ui.Image? image) => RepaintBoundary(
    child: CustomPaint(
      painter: _FlightPainter(
        image,
        widget.amount,
        widget.lowerFit,
        widget.upperFit,
        widget.lowerAlignment,
        widget.upperAlignment,
        widget.lowerRadius,
        widget.upperRadius,
      ),
      child: const SizedBox.expand(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final seed = widget.seed ?? _returning;
    return seed == null
        ? _paint(_info?.image)
        : ValueListenableBuilder<ui.Image?>(
            valueListenable: seed,
            builder: (_, image, __) => _paint(image),
          );
  }
}

class _FlightPainter extends CustomPainter {
  _FlightPainter(
    this.image,
    this.amount,
    this.lowerFit,
    this.upperFit,
    this.lowerAlignment,
    this.upperAlignment,
    this.lowerRadius,
    this.upperRadius,
  ) : super(repaint: amount);
  final ui.Image? image;
  final Animation<double> amount;
  final BoxFit lowerFit, upperFit;
  final Alignment lowerAlignment, upperAlignment;
  final double lowerRadius, upperRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final photo = image;
    if (photo == null || size.isEmpty) return;
    final t = amount.value.clamp(0.0, 1.0);
    final geometry = photoFlightGeometry(
      Size(photo.width.toDouble(), photo.height.toDouble()),
      size,
      t,
      lowerFit,
      upperFit,
      lowerAlignment: lowerAlignment,
      upperAlignment: upperAlignment,
    );
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        geometry.destination,
        Radius.circular(ui.lerpDouble(lowerRadius, upperRadius, t)!),
      ),
    );
    canvas.drawImageRect(
      photo,
      geometry.source,
      geometry.destination,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlightPainter old) =>
      old.image != image ||
      old.amount != amount ||
      old.lowerFit != lowerFit ||
      old.upperFit != upperFit ||
      old.lowerAlignment != lowerAlignment ||
      old.upperAlignment != upperAlignment ||
      old.lowerRadius != lowerRadius ||
      old.upperRadius != upperRadius;
}
