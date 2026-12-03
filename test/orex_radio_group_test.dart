import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/shared/widgets/orex_radio_group.dart';

void main() {
  testWidgets('Android arrows leave radio options unchanged until Select',
      (tester) async {
    final first = FocusNode();
    final second = FocusNode();
    final next = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    addTearDown(next.dispose);
    var selected = 1;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            StatefulBuilder(
              builder: (context, setState) => OrexRadioGroup<int>(
                groupValue: selected,
                onChanged: (value) => setState(() => selected = value!),
                child: Column(
                  children: [
                    RadioListTile(value: 1, focusNode: first),
                    RadioListTile(value: 2, focusNode: second),
                  ],
                ),
              ),
            ),
            TextButton(
              focusNode: next,
              onPressed: () {},
              child: const Text('Next'),
            ),
          ],
        ),
      ),
    ));

    first.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(second.hasPrimaryFocus, isTrue);
    expect(selected, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(selected, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(next.hasPrimaryFocus, isTrue);
    expect(selected, 2);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
