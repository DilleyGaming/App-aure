import 'package:flutter/material.dart';

import 'install_api_client.dart';
import 'installer_models.dart';

/// Owner-side claim form. Username/password controllers are disposed immediately;
/// neither credentials nor the one-use invitation token enter persistent storage.
class OwnerClaimScreen extends StatefulWidget {
  const OwnerClaimScreen(
      {super.key, required this.invitation, required this.gateway});
  final OwnerInvitation invitation;
  final InstallGateway gateway;
  @override
  State<OwnerClaimScreen> createState() => _OwnerClaimScreenState();
}

class _OwnerClaimScreenState extends State<OwnerClaimScreen> {
  final username = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> claim() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.gateway.claimOwner(
          invitationToken: widget.invitation.token,
          username: normalizeInstallText(username.text),
          password: password.text);
      password.clear();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      password.clear();
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Crear cuenta del dueño')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Caja ${widget.invitation.boxId}'),
        TextField(
            controller: username,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Usuario'),
            onChanged: (_) => setState(() {})),
        TextField(
            controller: password,
            obscureText: true,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Contraseña'),
            onChanged: (_) => setState(() {})),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.redAccent)),
        FilledButton(
            onPressed:
                busy || username.text.trim().isEmpty || password.text.isEmpty
                    ? null
                    : claim,
            child: busy
                ? const CircularProgressIndicator()
                : const Text('Crear cuenta y aceptar casa')),
      ]));
}
