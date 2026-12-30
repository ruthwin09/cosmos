import 'package:flutter/material.dart';

DateTime storeTime(int at) => DateTime.fromMillisecondsSinceEpoch(
  at,
  isUtc: true,
).add(const Duration(hours: 5, minutes: 30));
String dateLabel(int at) {
  final t = storeTime(at);
  const names = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${t.day} ${names[t.month - 1]} ${t.year}';
}

String timeLabel(int at) {
  final t = storeTime(at);
  return "${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}";
}

class OrderTimeline extends StatelessWidget {
  const OrderTimeline(this.events, {super.key});
  final List events;
  @override
  Widget build(BuildContext context) {
    const accent = Color(0xff86243d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < events.length; i++) ...[
          if (i == 0 ||
              dateLabel(events[i]['at']) != dateLabel(events[i - 1]['at']))
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text(
                '${dateLabel(events[i]["at"])}   ·   IST',
                style: const TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, size: 17, color: accent),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    events[i]['status'],
                    style: TextStyle(
                      fontWeight: i == events.length - 1
                          ? FontWeight.bold
                          : FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  timeLabel(events[i]['at']),
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xff625058),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
