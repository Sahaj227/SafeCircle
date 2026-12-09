import 'package:flutter/material.dart';
import '../../../app/theme.dart';

class HoldAlertControl extends StatelessWidget {
  const HoldAlertControl({
    super.key,
    required this.onHold,
    required this.onConfirm,
    this.busy = false,
  });
  final VoidCallback onHold;
  final VoidCallback onConfirm;
  final bool busy;

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox.square(
      dimension: 174,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x51ff315a),
              blurRadius: 38,
              spreadRadius: 5,
            ),
            BoxShadow(
              color: Color(0x29ff315a),
              blurRadius: 56,
              spreadRadius: 9,
            ),
          ],
        ),
        child: Material(
          color: alarm,
          shape: const CircleBorder(),
          elevation: 5,
          shadowColor: const Color(0xff9e2330),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: busy ? null : onConfirm,
            onLongPress: busy ? null : onHold,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (busy)
                    const CircularProgressIndicator(color: Colors.white)
                  else
                    const Icon(
                      Icons.sos_rounded,
                      size: 54,
                      color: Colors.white,
                    ),
                  const SizedBox(height: 5),
                  Text(
                    busy ? 'Submitting' : 'Hold to alert',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
