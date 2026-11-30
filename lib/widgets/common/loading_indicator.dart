import 'package:flutter/material.dart';
import '../../theme/dsh_colors.dart';

class DshLoadingIndicator extends StatelessWidget {
  final String? message;

  const DshLoadingIndicator({Key? key, this.message}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation(DshColors.accentPrimary),
          ),
          if (message != null) ...[
            SizedBox(height: 16),
            Text(
              message!,
              style: TextStyle(color: DshColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
