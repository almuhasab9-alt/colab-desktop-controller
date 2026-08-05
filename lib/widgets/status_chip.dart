import 'package:flutter/material.dart';

/// شريحة حالة ملوّنة
class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  factory StatusChip.ok(String label) => StatusChip(
    label: label,
    color: Colors.greenAccent,
    icon: Icons.check_circle,
  );
  factory StatusChip.warn(String label) => StatusChip(
    label: label,
    color: Colors.orangeAccent,
    icon: Icons.warning_amber,
  );
  factory StatusChip.bad(String label) =>
      StatusChip(label: label, color: Colors.redAccent, icon: Icons.error);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Text(label, style: TextStyle(color: color, fontSize: 12)),
        ],
      ),
    );
  }
}
