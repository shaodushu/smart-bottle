import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class MascotView extends StatelessWidget {
  const MascotView({super.key, this.size = 62, this.gray = false});

  final double size;
  final bool gray;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SvgPicture.asset(
        gray
            ? 'assets/mascot/mascot_gray.svg'
            : 'assets/mascot/mascot_blue.svg',
        width: size,
        height: size,
        fit: BoxFit.contain,
      ),
    );
  }
}
