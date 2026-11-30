import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class DshLoadingIndicator extends StatelessWidget {
  final String? message;

  const DshLoadingIndicator({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation(p.accent),
          ),
          if (message != null) ...[
            const SizedBox(height: 16),
            Text(
              message!,
              style: TextStyle(color: p.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
