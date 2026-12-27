import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:tweaxy/media/bounded_image.dart';

/// Identity belongs to the mounted media instance, not its post ID. The
/// same identity can be forwarded to its detail route, but unrelated retained
/// lists never share a Hero. A route whose image changes gets a new identity.
class PhotoHeroTag {
  PhotoHeroTag(this.source) : thumbnail = source;
  final ImageProvider source;
  ImageProvider thumbnail;
  double? naturalAspect;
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
    this.access,
  });
  final ValueListenable<bool>? access;
  final ImageProvider provider;
  final BoxFit fit;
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
  final flight = _PhotoFlight(
    provider: photo,
    amount: amount,
    lowerFit: lower?.fit ?? BoxFit.cover,
    upperFit: upper?.fit ?? BoxFit.contain,
    lowerRadius: lower?.radius ?? 0,
    upperRadius: upper?.radius ?? 0,
  );
  final access = upper?.access ?? lower?.access;
  // A camera/photo lease was granted when the viewer was opened. If the
  // underlying post is removed/revoked during a shared flight, remove the
  // flying image in that same frame instead of fading a private pixel away.
  return access == null
      ? flight
      : ValueListenableBuilder<bool>(
          valueListenable: access,
          builder: (_, allowed, child) =>
              allowed ? child! : const ColoredBox(color: Colors.black),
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
    this.sharedTag,
    this.seedThumbnail = false,
  });

  final ImageProvider image;
  final double radius;
  final ValueChanged<Object> onOpen;
  final Widget child;
  final double? maxHeight;
  final PhotoHeroTag? sharedTag;
  final bool seedThumbnail;

  @override
  State<MediaPhotoAnchor> createState() => _MediaPhotoAnchorState();
}

class _MediaPhotoAnchorState extends State<MediaPhotoAnchor> {
  late PhotoHeroTag _ownedTag = PhotoHeroTag(widget.image);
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
    PhotoHeroTag tag,
  ) {
    if (tag.naturalAspect != null || _observing == provider) return;
    _stopAspect();
    _observing = provider;
    final stream = provider.resolve(createLocalImageConfiguration(context));
    _aspectStream = stream;
    final listener = ImageStreamListener((info, _) {
      if (mounted && info.image.height > 0) {
        tag.naturalAspect = info.image.width / info.image.height;
      }
      info.dispose();
      _stopAspect();
    }, onError: (_, __) => _stopAspect());
    _aspectListener = listener;
    stream.addListener(listener);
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
        ),
      );
      if (widget.seedThumbnail) tag.thumbnail = provider;
      if (shared != null &&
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
          widget.onOpen(tag);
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
              fit: BoxFit.cover,
              radius: widget.radius,
              child: widget.child,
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
  BoxFit upperFit,
) {
  final t = progress.clamp(0.0, 1.0);
  final inputBounds = Offset.zero & input;
  final bounds = Offset.zero & size;
  final lower = applyBoxFit(lowerFit, input, size);
  final upper = applyBoxFit(upperFit, input, size);
  final source = Rect.lerp(
    Alignment.center.inscribe(lower.source, inputBounds),
    Alignment.center.inscribe(upper.source, inputBounds),
    t,
  )!;
  final fitted = applyBoxFit(BoxFit.contain, source.size, size);
  return (
    source: source,
    destination: Alignment.center.inscribe(fitted.destination, bounds),
  );
}

class _PhotoFlight extends StatefulWidget {
  const _PhotoFlight({
    required this.provider,
    required this.amount,
    required this.lowerFit,
    required this.upperFit,
    required this.lowerRadius,
    required this.upperRadius,
  });
  final ImageProvider provider;
  final Animation<double> amount;
  final BoxFit lowerFit, upperFit;
  final double lowerRadius, upperRadius;
  @override
  State<_PhotoFlight> createState() => _PhotoFlightState();
}

class _PhotoFlightState extends State<_PhotoFlight> {
  ImageStream? _stream;
  ImageInfo? _info;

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
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _FlightPainter(
        _info?.image,
        widget.amount,
        widget.lowerFit,
        widget.upperFit,
        widget.lowerRadius,
        widget.upperRadius,
      ),
      child: const SizedBox.expand(),
    ),
  );
}

class _FlightPainter extends CustomPainter {
  _FlightPainter(
    this.image,
    this.amount,
    this.lowerFit,
    this.upperFit,
    this.lowerRadius,
    this.upperRadius,
  ) : super(repaint: amount);
  final ui.Image? image;
  final Animation<double> amount;
  final BoxFit lowerFit, upperFit;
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
      old.lowerRadius != lowerRadius ||
      old.upperRadius != upperRadius;
}
