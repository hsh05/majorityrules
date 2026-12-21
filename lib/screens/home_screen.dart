import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/room_service.dart';
import '../util.dart';
import 'receipt_screen.dart';
import 'room_screen.dart';

class HomeScreen extends StatelessWidget {
    const HomeScreen({super.key});

    Future<void> _create(BuildContext context) async {
        await guarded(context, () async {
            final code = await RoomService().createRoom();
            if (!context.mounted) return;
            Navigator.push(context, MaterialPageRoute(builder: (_) => RoomScreen(code: code)));
        });
    }

    Future<void> _join(BuildContext context) async {
        final ctl = TextEditingController();
        final code = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
                title: const Text('Join a room'),
                content: TextField(
                    controller: ctl,
                    autofocus: true,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '6-digit code'),
                    onSubmitted: (v) => Navigator.pop(ctx, v),
                ),
                actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Join')),
                ],
            ),
        );
        if (code == null || !context.mounted) return;
        if (code.trim().length != 6) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Codes are 6 digits.')));
            return;
        }
        await guarded(context, () async {
            await RoomService().joinRoom(code.trim());
            if (!context.mounted) return;
            Navigator.push(context, MaterialPageRoute(builder: (_) => RoomScreen(code: code.trim())));
        });
    }

    @override
    Widget build(BuildContext context) {
        final t = Theme.of(context);
        final cs = t.colorScheme;
        final name = FirebaseAuth.instance.currentUser?.displayName ?? '';
        return Scaffold(
            body: SafeArea(
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: ListView(
                            padding: const EdgeInsets.all(24),
                            children: [
                                const SizedBox(height: 12),
                                Text('Hi $name', style: t.textTheme.titleMedium),
                                Text('What are we sorting out?',
                                    style: t.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800)),
                                const SizedBox(height: 24),
                                _Tile(
                                    color: cs.primaryContainer,
                                    onColor: cs.onPrimaryContainer,
                                    icon: Icons.how_to_vote_rounded,
                                    title: 'Majority Rules',
                                    subtitle: 'Everyone suggests ideas, then a bracket vote picks the winner.',
                                    actions: [
                                        FilledButton.icon(
                                            onPressed: () => _create(context),
                                            icon: const Icon(Icons.add_rounded),
                                            label: const Text('Create room')),
                                        FilledButton.tonalIcon(
                                            onPressed: () => _join(context),
                                            icon: const Icon(Icons.login_rounded),
                                            label: const Text('Join with code')),
                                    ],
                                ),
                                const SizedBox(height: 16),
                                _Tile(
                                    color: cs.tertiaryContainer,
                                    onColor: cs.onTertiaryContainer,
                                    icon: Icons.receipt_long_rounded,
                                    title: 'Split a receipt',
                                    subtitle: 'Snap a photo and get who owes what, tax and tip included.',
                                    actions: [
                                        FilledButton.icon(
                                            onPressed: () => Navigator.push(context,
                                                MaterialPageRoute(builder: (_) => const ReceiptScreen())),
                                            icon: const Icon(Icons.photo_camera_rounded),
                                            label: const Text('Scan receipt')),
                                    ],
                                ),
                            ],
                        ),
                    ),
                ),
            ),
        );
    }
}

class _Tile extends StatelessWidget {
    final Color color, onColor;
    final IconData icon;
    final String title, subtitle;
    final List<Widget> actions;
    const _Tile(
        {required this.color,
        required this.onColor,
        required this.icon,
        required this.title,
        required this.subtitle,
        required this.actions});

    @override
    Widget build(BuildContext context) {
        final t = Theme.of(context);
        return Card(
            elevation: 0,
            color: color,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        Icon(icon, size: 36, color: onColor),
                        const SizedBox(height: 12),
                        Text(title,
                            style: t.textTheme.headlineSmall?.copyWith(color: onColor, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(subtitle, style: t.textTheme.bodyLarge?.copyWith(color: onColor)),
                        const SizedBox(height: 16),
                        Wrap(spacing: 12, runSpacing: 8, children: actions),
                    ],
                ),
            ),
        );
    }
}