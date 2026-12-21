import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/room_service.dart';
import '../util.dart';

class RoomScreen extends StatelessWidget {
    final String code;
    RoomScreen({super.key, required this.code});
    final svc = RoomService();

    @override
    Widget build(BuildContext context) {
        return StreamBuilder<DocumentSnapshot<Json>>(
            stream: svc.room(code).snapshots(),
            builder: (context, snap) {
                if (!snap.hasData) {
                    return const Scaffold(body: Center(child: CircularProgressIndicator()));
                }
                if (!snap.data!.exists) {
                    return Scaffold(
                        appBar: AppBar(), body: const Center(child: Text('This room no longer exists.')));
                }
                final room = snap.data!.data()!;
                final phase = room['phase'] as String;
                final isHost = room['hostUid'] == svc.uid;

                return Scaffold(
                    appBar: AppBar(
                        title: Text('Room $code'),
                        actions: [
                            IconButton(
                                tooltip: 'Copy code',
                                icon: const Icon(Icons.copy_rounded),
                                onPressed: () {
                                    Clipboard.setData(ClipboardData(text: code));
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(const SnackBar(content: Text('Code copied')));
                                },
                            ),
                        ],
                    ),
                    body: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        child: KeyedSubtree(
                            key: ValueKey(phase == 'vote' ? 'vote${room['round']}' : phase),
                            child: switch (phase) {
                                'lobby' => _Lobby(code: code, svc: svc),
                                'suggest' => _Suggest(code: code, svc: svc, isHost: isHost),
                                'vote' => _Vote(code: code, room: room, svc: svc),
                                _ => _Results(room: room),
                            },
                        ),
                    ),
                    bottomNavigationBar: _HostBar(code: code, phase: phase, isHost: isHost, svc: svc),
                );
            },
        );
    }
}

class _HostBar extends StatefulWidget {
    final String code, phase;
    final bool isHost;
    final RoomService svc;
    const _HostBar({required this.code, required this.phase, required this.isHost, required this.svc});

    @override
    State<_HostBar> createState() => _HostBarState();
}

class _HostBarState extends State<_HostBar> {
    // Blocks double taps: two quick "Close round" taps would otherwise tally twice
    // and skip a round.
    bool _busy = false;

    Future<void> _run(Future<void> Function() action) async {
        if (_busy) return;
        setState(() => _busy = true);
        await guarded(context, action);
        if (mounted) setState(() => _busy = false);
    }

    @override
    Widget build(BuildContext context) {
        final code = widget.code, svc = widget.svc;
        if (!widget.isHost) {
            return const SafeArea(
                child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 12),
                        Text('Waiting for the host...'),
                    ]),
                ),
            );
        }
        final (label, icon, action) = switch (widget.phase) {
            'lobby' => ('Start suggesting', Icons.lightbulb_rounded, () => svc.setPhase(code, 'suggest')),
            'suggest' => ('Start voting', Icons.how_to_vote_rounded, () => svc.startVoting(code)),
            'vote' => ('Close round', Icons.flag_rounded, () => svc.closeRound(code)),
            _ => ('Play again', Icons.replay_rounded, () => svc.resetGame(code)),
        };
        return SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        onPressed: _busy ? null : () => _run(action),
                        icon: _busy
                            ? const SizedBox(
                                height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(icon),
                        label: Text(label),
                    ),
                ),
            ),
        );
    }
}

class _Lobby extends StatelessWidget {
    final String code;
    final RoomService svc;
    const _Lobby({required this.code, required this.svc});

    @override
    Widget build(BuildContext context) {
        final t = Theme.of(context);
        return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                    Card(
                        elevation: 0,
                        color: t.colorScheme.primaryContainer,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                        child: SizedBox(
                            width: double.infinity,
                            child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 28),
                                child: Column(children: [
                                    Text('Share this code', style: t.textTheme.titleMedium),
                                    const SizedBox(height: 8),
                                    Text(code.split('').join(' '),
                                        style: t.textTheme.displayMedium?.copyWith(
                                            fontWeight: FontWeight.w800, color: t.colorScheme.onPrimaryContainer)),
                                ]),
                            ),
                        ),
                    ),
                    const SizedBox(height: 24),
                    Text('In the room', style: t.textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Expanded(
                        child: StreamBuilder<QuerySnapshot<Json>>(
                            stream: svc.room(code).collection('players').orderBy('joinedAt').snapshots(),
                            builder: (context, snap) {
                                final docs = snap.data?.docs ?? [];
                                return SingleChildScrollView(
                                    child: Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                            for (final d in docs)
                                                Chip(
                                                    avatar: CircleAvatar(
                                                        child: Text((d['name'] as String).characters.first.toUpperCase())),
                                                    label: Text(d['name'] as String),
                                                ),
                                        ],
                                    ),
                                );
                            },
                        ),
                    ),
                ],
            ),
        );
    }
}

class _Suggest extends StatefulWidget {
    final String code;
    final RoomService svc;
    final bool isHost;
    const _Suggest({required this.code, required this.svc, required this.isHost});
    @override
    State<_Suggest> createState() => _SuggestState();
}

class _SuggestState extends State<_Suggest> {
    final _ctl = TextEditingController();

    @override
    void dispose() {
        _ctl.dispose();
        super.dispose();
    }

    Future<void> _add() async {
        final text = _ctl.text;
        _ctl.clear();
        await guarded(context, () => widget.svc.addIdea(widget.code, text));
    }

    @override
    Widget build(BuildContext context) {
        final t = Theme.of(context);
        return Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                    Text('What are the options?',
                        style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    TextField(
                        controller: _ctl,
                        maxLength: 40,
                        onSubmitted: (_) => _add(),
                        decoration: InputDecoration(
                            labelText: 'Add an idea',
                            suffixIcon: IconButton(icon: const Icon(Icons.add_circle_rounded), onPressed: _add),
                        ),
                    ),
                    Expanded(
                        child: StreamBuilder<QuerySnapshot<Json>>(
                            stream: widget.svc.room(widget.code).collection('ideas').orderBy('createdAt').snapshots(),
                            builder: (context, snap) {
                                final docs = snap.data?.docs ?? [];
                                if (docs.isEmpty) {
                                    return const Center(child: Text('No ideas yet. Be the first.'));
                                }
                                return ListView(
                                    children: [
                                        for (final d in docs)
                                            Card(
                                                elevation: 0,
                                                color: t.colorScheme.surfaceContainerHighest,
                                                child: ListTile(
                                                    title: Text(d['text'] as String),
                                                    subtitle: Text(d['authorName'] as String),
                                                    trailing: d['authorUid'] == widget.svc.uid || widget.isHost
                                                        ? IconButton(
                                                            icon: const Icon(Icons.close_rounded),
                                                            onPressed: () => widget.svc.deleteIdea(widget.code, d.id))
                                                        : null,
                                                ),
                                            ),
                                    ],
                                );
                            },
                        ),
                    ),
                ],
            ),
        );
    }
}

class _Vote extends StatelessWidget {
    final String code;
    final Json room;
    final RoomService svc;
    const _Vote({required this.code, required this.room, required this.svc});

    @override
    Widget build(BuildContext context) {
        final t = Theme.of(context);
        final round = room['round'] as int;
        final matchups = (room['matchups'] as List).map((m) => Map<String, dynamic>.from(m)).toList();

        return StreamBuilder<QuerySnapshot<Json>>(
            stream: svc.room(code).collection('votes').where('round', isEqualTo: round).snapshots(),
            builder: (context, snap) {
                final counts = <int, Map<String, int>>{};
                final mine = <int, String>{};
                for (final d in snap.data?.docs ?? <QueryDocumentSnapshot<Json>>[]) {
                    final v = d.data();
                    final m = v['match'] as int;
                    counts.putIfAbsent(m, () => {});
                    counts[m]![v['choice'] as String] = (counts[m]![v['choice']] ?? 0) + 1;
                    if (v['uid'] == svc.uid) mine [m] = v['choice'] as String;
                }

                Widget option(Json o, int i) {
                    final id = o['id'] as String;
                    final c = counts[i]?[id] ?? 0;
                    final total = (counts[i]?.values.fold<int>(0, (a, b) => a + b)) ?? 0;
                    final selected = mine[i] == id;
                    final cs = t.colorScheme;
                    return Expanded(
                        child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => guarded(context, () => svc.castVote(code, round, i, id)),
                            child: AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                    color: selected ? cs.primaryContainer : cs.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: selected ? cs.primary : Colors.transparent, width: 2),
                                ),
                                child: Column(children: [
                                    Text(o['text'] as String,
                                        textAlign: TextAlign.center,
                                        style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 12),
                                    ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(value: total == 0 ? 0 : c / total, minHeight: 6),
                                    ),
                                    const SizedBox(height: 4),
                                    Text('$c vote${c == 1 ? '' : 's'}', style: t.textTheme.bodySmall),
                                ]),
                            ),
                        ),
                    );
                }

                return ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                        Text(matchups.length == 1 ? 'Final round' : 'Round $round',
                            style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        const Text('Tap your pick. You can change your mind until the host closes the round.'),
                        const SizedBox(height: 16),
                        for (var i = 0; i < matchups.length; i++)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: matchups[i]['b'] == null
                                    ? Card(
                                        elevation: 0,
                                        color: t.colorScheme.secondaryContainer,
                                        child: ListTile(
                                            leading: const Icon(Icons.fast_forward_rounded),
                                            title: Text(matchups[i]['a']['text'] as String),
                                            subtitle: const Text('Free pass to the next round'),
                                        ),
                                    )
                                // IntrinsicHeight gives the stretched Row a finite height
                                // inside the ListView, so both cards match in height.
                                : IntrinsicHeight(
                                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                        option(Map<String, dynamic>.from(matchups[i]['a']), i),
                                        Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 8),
                                            child: Center(child: Text('VS', style: t.textTheme.labelLarge)),
                                        ),
                                        option(Map<String, dynamic>.from(matchups[i]['b']), i),
                                    ]),
                                ),
                            ),
                    ],
                );
            },
        );
    }
}

class _Results extends StatelessWidget {
    final Json room;
    const _Results({required this.room});

    @override
    Widget build(BuildContext context) {
        final t = Theme.of(context);
        final winner = (room['winner'] as Map?)?['text'] as String? ?? '—';
        return Center(
            child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 700),
                curve: Curves.elasticOut,
                builder: (context, v, child) => Transform.scale(scale: v, child: child),
                child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.emoji_events_rounded, size: 96, color: t.colorScheme.primary),
                        const SizedBox(height: 16),
                        Text('The majority has spoken', style: t.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        Text(winner,
                            textAlign: TextAlign.center,
                            style: t.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
                    ]),
                ),
            ),
        );
    }
}