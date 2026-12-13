import 'dart:async';
import 'package:flutter/material.dart';

/// Retain visited destinations and cross-fade only the old and selected pages.
/// Selection is immediate: no horizontal travel or queued navigation.
class RetainedPageView extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final List<Future<void>>? readiness;
  final VoidCallback? onPrepared;
  const RetainedPageView({
    super.key,
    required this.index,
    required this.children,
    this.readiness,
    this.onPrepared,
  }) : assert(index >= 0 && index < children.length),
       assert(readiness == null || readiness.length == children.length);

  @override
  State<RetainedPageView> createState() => _RetainedPageViewState();
}

class _RetainedPageViewState extends State<RetainedPageView>
    with SingleTickerProviderStateMixin {
  final _disposed = Completer<void>();
  late final AnimationController _transition;
  late final Animation<double> _incoming, _outgoing;
  late bool _preparing = widget.readiness != null;
  late int _active = widget.index;
  int? _previous;
  late final _visited = <int>{widget.index};
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _transition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1,
    )..addStatusListener(_completed);
    _incoming = _transition.drive(CurveTween(curve: Curves.easeInOut));
    _outgoing = ReverseAnimation(_incoming);
    if (_preparing) {
      final readiness = widget.readiness!
          .map(
            (future) => future.then<void>(
              (_) {},
              onError: (Object _, StackTrace __) {},
            ),
          )
          .toList();
      WidgetsBinding.instance.addPostFrameCallback((_) => _prepare(readiness));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _previous = null;
      _transition.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant RetainedPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_preparing || widget.index == _active) return;
    _previous = _reduceMotion ? null : _active;
    _active = widget.index;
    _visited.add(_active);
    if (_reduceMotion) {
      _transition.value = 1;
    } else {
      _transition.forward(from: 0);
    }
  }

  void _completed(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && _previous != null) {
      setState(() => _previous = null);
    }
  }

  Future<void> _prepare(List<Future<void>> readiness) async {
    for (var index = 0; index < readiness.length; index++) {
      if (!mounted) return;
      setState(() {
        _active = index;
        _visited.add(index);
      });
      await _nextFrame();
      if (!mounted) return;
      await Future.any([readiness[index], _disposed.future]);
      if (!mounted) return;
      await _nextFrame();
    }
    if (!mounted) return;
    setState(() => _active = widget.index);
    await _nextFrame();
    if (!mounted) return;
    setState(() => _preparing = false);
    widget.onPrepared?.call();
  }

  Future<void> _nextFrame() {
    WidgetsBinding.instance.scheduleFrame();
    return WidgetsBinding.instance.endOfFrame;
  }

  @override
  void dispose() {
    _disposed.complete();
    _transition.dispose();
    super.dispose();
  }

  Widget _destination(int index) {
    final active = index == _active;
    final visible = active || index == _previous;
    return Offstage(
      key: ValueKey(index),
      offstage: !visible,
      child: TickerMode(
        enabled: active,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: IgnorePointer(
              ignoring: !active,
              child: HeroMode(
                enabled: active,
                child: FadeTransition(
                  opacity: active ? _incoming : _outgoing,
                  alwaysIncludeSemantics: active,
                  child: RepaintBoundary(
                    child: ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: PrimaryScrollController.none(
                        child: widget.children[index],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        // Keyed destinations stay mounted when their paint order changes.
        for (final index in _visited)
          if (index != _active && index != _previous) _destination(index),
        if (_previous != null) _destination(_previous!),
        _destination(_active),
      ],
    ),
  );
}
