import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/retained_page_view.dart';

class _Page extends StatefulWidget {
  final int index;
  final List<int> created;
  final VoidCallback onTap;
  const _Page(this.index, this.created, this.onTap);
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    widget.created[widget.index]++;
  }

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      for (var i = 0; i < 40; i++)
        SizedBox(
          height: 70,
          child: TextButton(
            onPressed: widget.onTap,
            child: Text('Page ${widget.index} ligne $i'),
          ),
        ),
    ],
  );
}

Future<void> _open(
  WidgetTester tester,
  ValueNotifier<int> selection,
  List<Widget> pages, {
  List<Future<void>>? readiness,
  VoidCallback? onPrepared,
  bool reducedMotion = false,
}) => tester.pumpWidget(
  MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
      child: child!,
    ),
    home: Scaffold(
      body: ValueListenableBuilder<int>(
        valueListenable: selection,
        builder: (_, index, _) => RetainedPageView(
          index: index,
          children: pages,
          readiness: readiness,
          onPrepared: onPrepared,
        ),
      ),
    ),
  ),
);

Animation<double> _opacity(WidgetTester tester, int index) => tester
    .widget<FadeTransition>(
      find
          .descendant(
            of: find.byKey(ValueKey(index)),
            matching: find.byType(FadeTransition),
          )
          .first,
    )
    .opacity;

void main() {
  testWidgets('Startup prepares pages once before direct selection', (
    tester,
  ) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    final created = [0, 0, 0, 0];
    final ready = List.generate(4, (_) => Completer<void>());
    var prepared = 0;
    await _open(
      tester,
      selection,
      [for (var i = 0; i < 4; i++) _Page(i, created, () {})],
      readiness: ready.map((c) => c.future).toList(),
      onPrepared: () => prepared++,
    );
    for (var i = 0; i < 4; i++) {
      await tester.pumpAndSettle();
      expect(created[i], 1);
      expect(prepared, 0);
      ready[i].complete();
    }
    await tester.pumpAndSettle();
    expect(prepared, 1);
    expect(find.text('Page 0 ligne 0').hitTestable(), findsOneWidget);
    selection.value = 3;
    await tester.pump();
    expect(find.text('Page 3 ligne 0').hitTestable(), findsOneWidget);
    expect(find.text('Page 1 ligne 0').hitTestable(), findsNothing);
    expect(find.text('Page 2 ligne 0').hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(created, [1, 1, 1, 1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'A real cross-fade shows only old and new pages and remains interactive',
    (tester) async {
      final selection = ValueNotifier(0);
      addTearDown(selection.dispose);
      final builds = [0, 0, 0, 0];
      var taps = 0;
      final pages = [
        for (var i = 0; i < 4; i++)
          Builder(
            builder: (_) {
              builds[i]++;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: Center(child: Text('Destination $i')),
              );
            },
          ),
      ];
      await _open(tester, selection, pages);
      selection.value = 3;
      await tester.pump();
      expect(_opacity(tester, 0).value, 1);
      expect(_opacity(tester, 3).value, 0);
      await tester.pump(const Duration(milliseconds: 80));
      expect(_opacity(tester, 0).value, allOf(greaterThan(0), lessThan(1)));
      expect(_opacity(tester, 3).value, allOf(greaterThan(0), lessThan(1)));
      // The target responds while fading; the outgoing page cannot receive taps.
      await tester.tap(find.text('Destination 3'));
      expect(taps, 1);
      selection.value = 0;
      await tester.pump();
      selection.value = 3;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(_opacity(tester, 3).value, 1);
      expect(find.text('Destination 0').hitTestable(), findsNothing);
      expect(builds, [1, 0, 0, 1]);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Reduced motion switches without fading', (tester) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    await _open(tester, selection, const [
      Text('Initial'),
      Text('Destination'),
    ], reducedMotion: true);
    selection.value = 1;
    await tester.pump();
    expect(_opacity(tester, 1).value, 1);
    expect(find.text('Destination').hitTestable(), findsOneWidget);
    expect(find.text('Initial').hitTestable(), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Startup continues after an early data error', (tester) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    final ready = [Completer<void>(), Completer<void>()];
    var prepared = 0;
    await _open(
      tester,
      selection,
      const [SizedBox(), SizedBox()],
      readiness: ready.map((c) => c.future).toList(),
      onPrepared: () => prepared++,
    );
    await tester.pumpAndSettle();
    ready[1].completeError(StateError('early failure'));
    await tester.pump();
    ready[0].completeError(StateError('load failure'));
    await tester.pumpAndSettle();
    expect(prepared, 1);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Disposing during preparation cancels remaining work', (
    tester,
  ) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    final ready = [Completer<void>(), Completer<void>()];
    final created = [0, 0];
    var prepared = 0;
    await _open(
      tester,
      selection,
      [for (var i = 0; i < 2; i++) _Page(i, created, () {})],
      readiness: ready.map((c) => c.future).toList(),
      onPrepared: () => prepared++,
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    ready[0].complete();
    await tester.pumpAndSettle();
    expect(created, [1, 0]);
    expect(prepared, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Vertical scroll survives navigation and horizontal gestures do not navigate',
    (tester) async {
      final selection = ValueNotifier(0);
      addTearDown(selection.dispose);
      final created = [0, 0];
      await _open(tester, selection, [
        for (var i = 0; i < 2; i++) _Page(i, created, () {}),
      ]);
      await tester.drag(find.text('Page 0 ligne 0'), const Offset(0, -260));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(_Page).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      final offset = position.pixels;
      expect(offset, greaterThan(100));
      await tester.dragFrom(const Offset(650, 160), const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(650, 160),
          scrollDelta: Offset(600, 0),
        ),
      );
      await tester.pumpAndSettle();
      expect(selection.value, 0);
      selection.value = 1;
      await tester.pumpAndSettle();
      selection.value = 0;
      await tester.pumpAndSettle();
      expect(created, [1, 1]);
      expect(position.pixels, closeTo(offset, .01));
      expect(tester.takeException(), isNull);
    },
  );
}
