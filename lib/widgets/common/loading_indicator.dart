import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class DshLoadingIndicator extends StatelessWidget {
  final String? message;

  const DshLoadingIndicator({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation(DshColors.accentPrimary),
          ),
          if (message != null) ...[
            const SizedBox(height: 16),
            Text(
              message!,
              style: const TextStyle(color: DshColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
