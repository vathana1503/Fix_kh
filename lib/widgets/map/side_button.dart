import 'package:flutter/material.dart';

class SideButton extends StatelessWidget {
  final Widget icon;
  final VoidCallback onPressed;

  const SideButton({super.key, required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      shape: const CircleBorder(),
      child: InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: onPressed,
        child: SizedBox(width: 50, height: 50, child: Center(child: icon)),
      ),
    );
  }
}
