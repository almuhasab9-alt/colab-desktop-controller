import 'package:flutter/material.dart';

/// شريط أدوات عائم قابل للسحب والطيّ
class FloatingToolbar extends StatefulWidget {
  final VoidCallback onKeyboard;
  final VoidCallback onEsc;
  final VoidCallback onTab;
  final VoidCallback onCtrlAltDel;
  final VoidCallback onPaste;
  final VoidCallback onFullscreen;
  final VoidCallback onReload;

  const FloatingToolbar({
    super.key,
    required this.onKeyboard,
    required this.onEsc,
    required this.onTab,
    required this.onCtrlAltDel,
    required this.onPaste,
    required this.onFullscreen,
    required this.onReload,
  });

  @override
  State<FloatingToolbar> createState() => FloatingToolbarState();
}

class FloatingToolbarState extends State<FloatingToolbar> {
  Offset _pos = const Offset(8, 120);
  bool _expanded = false;

  void toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Positioned(
      left: _pos.dx.clamp(0, size.width - 60),
      top: _pos.dy.clamp(0, size.height - 320),
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => _pos += d.delta),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // زر الطي/الفتح الرئيسي
              _btn(
                _expanded ? Icons.close : Icons.build_circle,
                toggle,
                color: Colors.tealAccent,
              ),
              if (_expanded) ...[
                const SizedBox(height: 6),
                _btn(Icons.keyboard, widget.onKeyboard, tip: 'لوحة المفاتيح'),
                _btn(
                  Icons.content_paste,
                  widget.onPaste,
                  tip: 'لصق من الحافظة',
                ),
                _btn(Icons.exit_to_app, widget.onEsc, tip: 'Esc'),
                _btn(Icons.keyboard_tab, widget.onTab, tip: 'Tab'),
                _btn(
                  Icons.warning_amber,
                  widget.onCtrlAltDel,
                  tip: 'Ctrl+Alt+Del',
                ),
                _btn(Icons.fullscreen, widget.onFullscreen, tip: 'ملء الشاشة'),
                _btn(Icons.refresh, widget.onReload, tip: 'إعادة تحميل'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _btn(
    IconData icon,
    VoidCallback onTap, {
    String? tip,
    Color color = Colors.white,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Tooltip(
        message: tip ?? '',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(28),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: const Color(0xE6121A2A),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
              boxShadow: const [
                BoxShadow(blurRadius: 8, color: Colors.black54),
              ],
            ),
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      ),
    );
  }
}
