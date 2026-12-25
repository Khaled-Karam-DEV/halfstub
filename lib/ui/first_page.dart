import 'package:flutter/material.dart';

import '../data/demo_night.dart';
import 'look.dart';
import 'ticket_card.dart';

/// Foundation only: one ticket that tears when it is touched.
class FirstPage extends StatefulWidget {
  const FirstPage({super.key});
  @override
  State<FirstPage> createState() => _FirstPageState();
}

class _FirstPageState extends State<FirstPage> {
  bool _torn = false;
  @override
  Widget build(BuildContext context) {
    final t = demoNight.tickets[43];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Gap.page),
          child: Semantics(
            button: true,
            label: _torn ? 'In. ${t.guest}, seat ${t.seat}' : 'Tear the ticket of ${t.guest}',
            onTap: () => setState(() => _torn = !_torn),
            child: GestureDetector(
              excludeFromSemantics: true,
              onTap: () => setState(() => _torn = !_torn),
              child: TicketCard(
                state: _torn ? CardState.tear : CardState.whole,
                print: Print(
                  word: 'IN',
                  title: demoNight.title,
                  when: '$demoVenue, Saturday 16 January, 7.30',
                  guest: t.guest,
                  note: 'Front door, 7.12',
                  seat: t.seat,
                  stub: 'Front',
                  stubNote: 'The door keeps this half',
                  number: '0044',
                  roll: demoNight.roll,
                  seed: 44, //
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
