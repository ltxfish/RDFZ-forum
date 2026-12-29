part of 'post_detail_screen.dart';

Future<bool?> _showDiscussionSheet(BuildContext context, String postId) =>
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: CdColors.of(context).sheetScrim,
      sheetAnimationStyle: SceneMotion.sheet(context),
      builder: (_) => _DiscussionSheet(postId: postId),
    );

class _DiscussionSheet extends StatefulWidget {
  const _DiscussionSheet({required this.postId});
  final String postId;
  @override
  State<_DiscussionSheet> createState() => _DiscussionSheetState();
}

class _DiscussionSheetState extends State<_DiscussionSheet>
    with SingleTickerProviderStateMixin {
  final DraggableScrollableController _extent = DraggableScrollableController();
  late final AnimationController _settle;
  late CdStore _store;
  CdReplySession? _session;
  CdReplySession get _editor => _session!;
  ScrollController? _list;
  String? _seen;
  DiscussionArrivalCue? _arrival;
  SendOutcomeHandle? _sendOutcome;
  List<String> _ids = const [];
  double _available = 1, _minimum = .34, _middle = .58;
  static const _maximum = .96;
  double _dragStart = .58, _raw = .58, _cancelTarget = .58;
  double _settleFrom = .58, _settleTo = .58;
  double? _interruptedTarget;
  bool _dragging = false, _closing = false;
  // An automatic software-keyboard visit temporarily borrows the full
  // detent. Hardware focus alone must not turn a short discussion into an
  // empty fullscreen panel. A user's actual drag/step wins over automation.
  bool _keyboardVisible = false, _keyboardExpanded = false;
  bool _manualKeyboardDetent = false, _internalExtentMutation = false;
  double? _keyboardReturn, _deferredKeyboardSnap;
  int _keyboardGeneration = 0;
  final Set<int> _bodyPointers = {};
  bool _expandedReply = false;
  double get _current => _extent.isAttached ? _extent.size : _middle;
  List<double> get _stops => [
    _minimum,
    if (_middle > _minimum + .005 && _middle < _maximum - .005) _middle,
    _maximum,
  ];
  @override
  void initState() {
    super.initState();
    _extent.addListener(_extentChanged);
    _settle = AnimationController(vsync: this)
      ..addListener(() {
        if (!_extent.isAttached || _closing || _dragging) return;
        final next = (_settleFrom + (_settleTo - _settleFrom) * _settle.value)
            .clamp(_minimum, _maximum);
        // Don't cancel an otherwise unchanged extent/list activity for a
        // redundant controller tick.
        if ((next - _extent.size).abs() > .00001) _jumpExtent(next);
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_session != null) {
      _syncKeyboard();
      return;
    }
    _store = CdStore.of(context);
    _session = CdReplySession(_store.forum, widget.postId);
    _seen = _editor.committedId;
    _ids = _visible().map((r) => r.id).toList();
    _editor.addListener(_changed);
    _store.listenable.addListener(_storeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editor.allowed) _store.markViewed(widget.postId);
    });
    _syncKeyboard();
  }

  List<CdReply> _visible() =>
      _editor.allowed && _store.canDiscuss(widget.postId)
      ? _store
            .replies(widget.postId)
            .where(
              (r) =>
                  r.id != _editor.pendingId &&
                  !(_expandedReply &&
                      r.id == _editor.committedId &&
                      r.id != _seen),
            )
            .toList()
      : const [];
  void _storeChanged() {
    if (!mounted) return;
    final next = _visible().map((r) => r.id).toList();
    var changed = next.length != _ids.length;
    if (!changed) {
      for (var i = 0; i < next.length; i++) {
        if (next[i] != _ids[i]) {
          changed = true;
          break;
        }
      }
    }
    final scroll = _list;
    if (changed &&
        scroll != null &&
        scroll.hasClients &&
        scroll.offset > 6 &&
        !_editor.sending) {
      final oldExtent = scroll.position.maxScrollExtent,
          oldOffset = scroll.offset;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _closing ||
            !_editor.allowed ||
            !scroll.hasClients ||
            scroll.position.isScrollingNotifier.value)
          return;
        final delta = scroll.position.maxScrollExtent - oldExtent;
        scroll.jumpTo(
          (oldOffset + delta).clamp(0.0, scroll.position.maxScrollExtent),
        );
      });
    }
    _ids = next;
    setState(() {});
  }

  (bool, String?, String?)? _visibleState;

  void _changed() {
    if (!mounted) return;
    final id = _editor.committedId;
    if (_editor.phase == SendFeedbackPhase.ready &&
        _sendOutcome?.isTerminal == true) {
      _sendOutcome?.dismiss();
      _sendOutcome = null;
    }
    if (!_editor.allowed) {
      _sendOutcome?.dismiss();
      _sendOutcome = null;
      _arrival?.cancel();
      _arrival = null;
    } else if (id != null && id != _seen && !_expandedReply) {
      _seen = id;
      _arrival?.cancel();
      _arrival = DiscussionArrivalCue();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _closing || !_editor.allowed) return;
        final c = _list;
        if (c == null || !c.hasClients) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          c.jumpTo(0);
        } else {
          unawaited(
            c.animateTo(
              0,
              duration: const Duration(milliseconds: 200),
              curve: SceneMotion.settle,
            ),
          );
        }
      });
    }
    _syncKeyboard();
    final state = (_editor.allowed, _editor.pendingId, _editor.committedId);
    if (state != _visibleState) {
      _visibleState = state;
      setState(() {});
    }
  }

  void _jumpExtent(double size) {
    _internalExtentMutation = true;
    try {
      _extent.jumpTo(size);
    } finally {
      _internalExtentMutation = false;
    }
  }

  void _manualDetent() {
    ++_keyboardGeneration;
    _keyboardReturn = null;
    _deferredKeyboardSnap = null;
    // If the native keyboard is still opening, preserve the actual hand
    // decision even when the next metric frame finally arrives.
    if (_keyboardVisible) _manualKeyboardDetent = true;
  }

  void _extentChanged() {
    // A list drag can move DraggableScrollableSheet as well as its grab
    // handle. Only a real pointer-related, non-programmatic extent change
    // overrides an automatic keyboard visit; scrolling text alone does not.
    if (_bodyPointers.isNotEmpty && !_internalExtentMutation) {
      _settle.stop();
      _manualDetent();
    }
  }

  void _finishBodyPointer(PointerEvent e) {
    _bodyPointers.remove(e.pointer);
    if (_bodyPointers.isNotEmpty) return;
    final target = _deferredKeyboardSnap;
    _deferredKeyboardSnap = null;
    if (target != null && !_closing && !_dragging && _pointers.isEmpty) {
      _snap(target);
    }
  }

  void _keyboardSnap(double to) {
    final generation = ++_keyboardGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _closing ||
          _expandedReply ||
          generation != _keyboardGeneration ||
          !(ModalRoute.isCurrentOf(context) ?? true)) {
        return;
      }
      if (_dragging || _pointers.isNotEmpty) {
        // The grab's existing cancel/release rules remain authoritative.
        // A cancelled physical drag still resumes this automatic request.
        if (_dragging) {
          _deferredKeyboardSnap = to;
        } else {
          _interruptedTarget = to;
        }
        return;
      }
      if (_bodyPointers.isNotEmpty) {
        _deferredKeyboardSnap = to;
        return;
      }
      _snap(to);
    });
  }

  void _syncKeyboard() {
    if (_closing ||
        _expandedReply ||
        _session == null ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      return;
    }
    final visible = MediaQuery.viewInsetsOf(context).bottom > .5;
    if (visible != _keyboardVisible) {
      _keyboardVisible = visible;
      _manualKeyboardDetent = false;
      if (!visible) {
        final restore = _keyboardReturn;
        _keyboardReturn = null;
        _keyboardExpanded = false;
        // Wait for real layout constraints without the keyboard, then reuse
        // the original fraction (clamped to the current legal stop bounds).
        if (restore != null) _keyboardSnap(restore);
        return;
      }
    }
    if (!visible ||
        _keyboardExpanded ||
        _manualKeyboardDetent ||
        !_editor.focus.hasFocus ||
        _dragging) {
      return;
    }
    _keyboardExpanded = true;
    // didChangeDependencies sees the native metric *before* layout changes
    // minChildSize for the reduced keyboard viewport.
    final target = _settle.isAnimating ? _settleTo : _current;
    if (target >= _maximum - .005) return;
    _keyboardReturn = target;
    _keyboardSnap(_maximum);
  }

  void _snap(double to, {double releaseVelocity = 0}) {
    if (!_extent.isAttached || _closing) return;
    final target = to.clamp(_minimum, _maximum);
    final current = _extent.size;
    _settle.stop();
    _settleFrom = current;
    _settleTo = target;
    final distance = (target - current).abs() * _available;
    if (distance < .1 || MediaQuery.disableAnimationsOf(context)) {
      if ((target - current).abs() > .00001) _jumpExtent(target);
      return;
    }
    // Finger speed is in physical direction (down positive); detent extent
    // grows upward. Match toward-target release speed without an overshoot.
    final toward = (-releaseVelocity * (target - current).sign).clamp(
      0.0,
      3200.0,
    );
    final ms = (135 + .30 * distance - .018 * toward).clamp(110.0, 275.0);
    final tangent = (toward * ms / 1000 / distance).clamp(.7, 3.5);
    _settle.value = 0;
    _settle.animateTo(
      1,
      duration: Duration(milliseconds: ms.round()),
      curve: Cubic(.24, .24 * tangent, .42, 1),
    );
  }

  void _resumeInterrupted() {
    final target = _interruptedTarget;
    _interruptedTarget = null;
    if (target != null) _snap(target);
  }

  // SDK may dispatch DragEnd for PointerCancel after winning the gesture
  // arena. Track the physical pointer lifecycle: only a real up may dismiss.
  final Set<int> _pointers = {};
  bool _released = false, _invalid = false;
  void _pointerDown(PointerDownEvent e) {
    if (_pointers.isEmpty) {
      _released = false;
      _invalid = false;
      // Take the sheet into the hand at PointerDown, not after the drag
      // recognizer's slop. A tap/cancel without a drag resumes its old stop.
      if (_settle.isAnimating) {
        _interruptedTarget = _settleTo;
        _settle.stop();
      }
    }
    _pointers.add(e.pointer);
    if (_pointers.length > 1) {
      _invalid = true;
      _cancel();
    }
  }

  void _pointerUp(PointerUpEvent e) {
    if (!_pointers.remove(e.pointer) || _pointers.isNotEmpty) return;
    _released = !_invalid;
    if (!_dragging) _resumeInterrupted();
  }

  void _pointerCancel(PointerCancelEvent e) {
    if (_pointers.remove(e.pointer)) {
      _released = false;
      _invalid = true;
      _cancel();
      if (_pointers.isEmpty) _resumeInterrupted();
    }
  }

  void _start(DragStartDetails d) {
    if (!_extent.isAttached || _invalid || _pointers.length != 1) return;
    _settle.stop();
    _dragStart = _raw = _extent.size;
    _cancelTarget = _interruptedTarget ?? _dragStart;
    _interruptedTarget = null;
    _dragging = true;
  }

  void _update(DragUpdateDetails d) {
    if (!_extent.isAttached || !_dragging || _closing) return;
    _raw -= (d.primaryDelta ?? d.delta.dy) / _available;
    _jumpExtent(_raw.clamp(_minimum, _maximum));
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    final target = _deferredKeyboardSnap ?? _cancelTarget;
    _deferredKeyboardSnap = null;
    _snap(target);
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    if (!_released || _invalid || _pointers.isNotEmpty) {
      _cancel();
      return;
    }
    _dragging = false;
    _manualDetent();
    final v = d.primaryVelocity ?? d.velocity.pixelsPerSecond.dy;
    if (_raw < _minimum - 60 / _available && v > -120) {
      _close();
      return;
    }
    final projected = (_raw - v * .10 / _available).clamp(_minimum, _maximum);
    _snap(
      _stops.reduce(
        (a, b) => (projected - a).abs() <= (projected - b).abs() ? a : b,
      ),
      releaseVelocity: v,
    );
  }

  void _step(bool up) {
    final c = _current;
    final options = up
        ? _stops.where((x) => x > c + .01).toList()
        : _stops.where((x) => x < c - .01).toList();
    if (options.isNotEmpty) {
      _manualDetent();
      _snap(up ? options.first : options.last);
    }
  }

  void _close([bool source = false]) {
    if (_closing) return;
    _sendOutcome?.dismiss();
    _sendOutcome = null;
    _closing = true;
    _interruptedTarget = null;
    _settle.stop();
    _editor.focus.unfocus();
    Navigator.of(context).pop(source);
  }

  Future<void> _send() async {
    if (!_editor.canSend) return;
    final outcome = _sendOutcome = SendOutcomeHandle.begin(
      context,
      message: '正在本机保存…',
      deferLocalLoader: true,
      semanticLabel: '正在保存回复',
      intent: SendOutcomeIntent.reply,
    );
    final id = await _editor.send();
    if (!mounted || _closing || !_editor.allowed) {
      outcome?.dismiss();
      return;
    }
    if (id == null && _store.forum.saveOutcomeUncertain) {
      outcome?.dismiss();
      LocalReceipt.capture(context)?.show(
        ForumStore.storageUncertainEditorNotice,
        tone: LocalReceiptTone.error,
      );
      return;
    }
    if (id != null) {
      outcome?.succeed('已保存在本机', semanticLabel: '回复已保存在本机');
      HapticFeedback.lightImpact();
    } else {
      outcome?.fail(
        _editor.phase == SendFeedbackPhase.failed
            ? '保存失败 · 草稿已保留'
            : '回复未保存 · 当前受限',
      );
    }
  }

  Future<void> _expand(CdPost p) async {
    if (_expandedReply ||
        _editor.sending ||
        !_editor.allowed ||
        composerHasComposition(_editor.controller))
      return;
    final restoreFocus = _editor.focus.hasFocus;
    _expandedReply = true;
    _editor.focus.unfocus();
    try {
      await ComposeScreen.open(
        context,
        replyTo: p,
        collapseToReply: true,
        onReplyCollapseSettled: restoreFocus
            ? () {
                if (mounted &&
                    !_closing &&
                    !_expandedReply &&
                    _editor.allowed &&
                    (ModalRoute.isCurrentOf(context) ?? true)) {
                  _editor.focus.requestFocus();
                }
              }
            : null,
      );
    } finally {
      if (mounted && !_closing) {
        _expandedReply = false;
        _ids = _visible().map((r) => r.id).toList();
        _changed();
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    _sendOutcome?.dismiss();
    _arrival?.cancel();
    _store.listenable.removeListener(_storeChanged);
    _session?.removeListener(_changed);
    _session?.dispose();
    _settle.dispose();
    _extent.removeListener(_extentChanged);
    _extent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: LayoutBuilder(
      builder: (context, constraints) {
        _available = math.max(1, constraints.maxHeight);
        _minimum = math.max(
          .34,
          ((MediaQuery.textScalerOf(context).scale(16) > 22 ? 206 : 162) /
                  _available)
              .clamp(.34, .94),
        );
        _middle = math.max(.58, _minimum);
        return DraggableScrollableSheet(
          key: const ValueKey('discussion-detents'),
          controller: _extent,
          expand: false,
          minChildSize: _minimum,
          initialChildSize: _middle,
          maxChildSize: _maximum,
          shouldCloseOnMinExtent: false,
          snap: true,
          snapSizes: _middle > _minimum + .005 ? [_middle] : null,
          snapAnimationDuration: MediaQuery.disableAnimationsOf(context)
              ? const Duration(milliseconds: 1)
              : const Duration(milliseconds: 240),
          builder: (context, scroll) {
            _list = scroll;
            final colors = CdColors.of(context);
            final p = _store.post(widget.postId);
            final allowed = p != null && _editor.allowed;
            final replies = _visible();
            final replyIndexes = <String, int>{
              for (var i = 0; i < replies.length; i++)
                replies[i].id: replies.length - 1 - i,
            };
            return Material(
              key: const ValueKey('discussion-surface'),
              color: colors.bg,
              shape: colors.sheetShape,
              clipBehavior: Clip.antiAlias,
              child: ForumCanvas(
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      Listener(
                        onPointerDown: _pointerDown,
                        onPointerUp: _pointerUp,
                        onPointerCancel: _pointerCancel,
                        child: GestureDetector(
                          key: const ValueKey('discussion-grab'),
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragStart: _start,
                          onVerticalDragUpdate: _update,
                          onVerticalDragEnd: _end,
                          onVerticalDragCancel: _cancel,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              CampusSpacing.inset,
                              CampusSpacing.micro,
                              CampusSpacing.related,
                              0,
                            ),
                            child: Column(
                              children: [
                                Semantics(
                                  label: '调整讨论面板高度',
                                  onIncrease: () => _step(true),
                                  onDecrease: () => _step(false),
                                  child: Container(
                                    width: 35,
                                    height: 4,
                                    margin: const EdgeInsets.only(bottom: 2),
                                    decoration: BoxDecoration(
                                      color: colors.divider,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        allowed && p.board == null
                                            ? '群组讨论'
                                            : '班内讨论',
                                        key: const ValueKey('discussion-title'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: CdText.of(context).title
                                            .copyWith(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                    if (allowed)
                                      IconButton(
                                        tooltip: '查看原帖',
                                        constraints: const BoxConstraints(
                                          minWidth: CampusSpacing.minTouch,
                                          minHeight: CampusSpacing.minTouch,
                                        ),
                                        visualDensity: VisualDensity.standard,
                                        onPressed: () => _close(true),
                                        icon: const Icon(
                                          Icons.open_in_new_rounded,
                                          size: 20,
                                        ),
                                        color: colors.muted,
                                      ),
                                    IconButton(
                                      tooltip: '关闭讨论',
                                      constraints: const BoxConstraints(
                                        minWidth: CampusSpacing.minTouch,
                                        minHeight: CampusSpacing.minTouch,
                                      ),
                                      visualDensity: VisualDensity.standard,
                                      onPressed: _close,
                                      color: colors.muted,
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Listener(
                          onPointerDown: (e) => _bodyPointers.add(e.pointer),
                          onPointerUp: _finishBodyPointer,
                          onPointerCancel: _finishBodyPointer,
                          child: !allowed
                              ? ListView(
                                  controller: scroll,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(
                                        CampusSpacing.section,
                                      ),
                                      child: Text(
                                        '讨论不可见',
                                        style: CdText.of(context).body,
                                      ),
                                    ),
                                  ],
                                )
                              : Align(
                                  alignment: Alignment.topCenter,
                                  child: ListView.builder(
                                    key: const ValueKey('discussion-list'),
                                    controller: scroll,
                                    reverse: true,
                                    shrinkWrap: true,
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: const EdgeInsets.only(
                                      bottom: CampusSpacing.micro,
                                    ),
                                    itemCount:
                                        replies.length +
                                        (replies.isEmpty ? 2 : 1),
                                    findChildIndexCallback: (key) =>
                                        key is ValueKey<String>
                                        ? replyIndexes[key.value]
                                        : null,
                                    itemBuilder: (_, i) {
                                      if (replies.isEmpty && i == 0)
                                        return Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            CdDims.sidePad,
                                            CampusSpacing.related,
                                            CdDims.sidePad,
                                            CampusSpacing.inset,
                                          ),
                                          child: const CdEmptyDiscussion(
                                            compact: true,
                                          ),
                                        );
                                      if (i >= replies.length)
                                        return Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            CdDims.sidePad,
                                            CampusSpacing.micro,
                                            CdDims.sidePad,
                                            CampusSpacing.micro,
                                          ),
                                          child: Semantics(
                                            button: true,
                                            label: '查看原帖',
                                            child: InkWell(
                                              key: const ValueKey(
                                                'discussion-source',
                                              ),
                                              onTap: () => _close(true),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              child: ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                      minHeight: CampusSpacing
                                                          .minTouch,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    CampusInkMark(
                                                      color: colors.muted,
                                                      size: 14,
                                                      strokeWidth: CampusShape
                                                          .iconStroke,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              Flexible(
                                                                child: Text(
                                                                  p.author.name,
                                                                  style:
                                                                      CdText.of(
                                                                        context,
                                                                      ).identity,
                                                                  maxLines: 1,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                ),
                                                              ),
                                                              CampusIdentityBadge(
                                                                authorId:
                                                                    p.author.id,
                                                                size: 15,
                                                              ),
                                                            ],
                                                          ),
                                                          Text(
                                                            p.text,
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: CdText.of(
                                                              context,
                                                            ).muted,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    Icon(
                                                      Icons
                                                          .chevron_right_rounded,
                                                      color: colors.muted,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      final reply =
                                          replies[replies.length - 1 - i];
                                      return _ReplyTile(
                                        key: ValueKey(reply.id),
                                        reply: reply,
                                        cue: reply.id == _seen
                                            ? _arrival
                                            : null,
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ),
                      if (allowed)
                        ListenableBuilder(
                          listenable: _editor,
                          builder: (context, _) => _ReplyBar(
                            controller: _editor.controller,
                            focus: _editor.focus,
                            sending: _editor.sending,
                            phase: _editor.phase,
                            notice: _editor.notice,
                            restriction: _store.forum.campusRestriction,
                            storageUncertain: _store.forum.saveOutcomeUncertain,
                            restrictionUpdates: _store.listenable,
                            readRestriction: () =>
                                _store.forum.campusRestriction,
                            surface: colors.palette.canvas,
                            onSend: _send,
                            onExpand: () => _expand(p),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
