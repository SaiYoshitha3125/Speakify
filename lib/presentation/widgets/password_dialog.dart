import 'package:flutter/material.dart';

/// Prompts the user to enter a password for an encrypted PDF.
/// Returns the entered string, or null if the user cancelled.
Future<String?> showPdfPasswordDialog(
  BuildContext context, {
  bool isRetry = false,
}) async {
  return showDialog<String?>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _PasswordDialogContent(isRetry: isRetry),
  );
}

class _PasswordDialogContent extends StatefulWidget {
  const _PasswordDialogContent({required this.isRetry});

  final bool isRetry;

  @override
  State<_PasswordDialogContent> createState() => _PasswordDialogContentState();
}

class _PasswordDialogContentState extends State<_PasswordDialogContent> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Password Required'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            widget.isRetry
                ? 'That password did not unlock the PDF. Please try again.'
                : 'This PDF is password-protected. Enter the password to open it.',
            style: widget.isRetry
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            obscureText: _obscure,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'PDF Password',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Unlock'),
        ),
      ],
    );
  }
}
