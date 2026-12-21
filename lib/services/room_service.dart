import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

typedef Json = Map<String, dynamic>;

class RoomService {
  final _db = FirebaseFirestore.instance;

  String get uid => FirebaseAuth.instance.currentUser!.uid;
  String get name => FirebaseAuth.instance.currentUser?.displayName ?? 'Player';

  DocumentReference<Json> room(String code) => _db.collection('rooms').doc(code);

  // ---- rooms ----------------------------------------------------------

  Future<String> createRoom() async {
    final rnd = Random.secure();
    for (var i = 0; i < 10; i++) {
      final code = (100000 + rnd.nextInt(900000)).toString();
      final created = await _db.runTransaction<bool>((tx) async {
        if ((await tx.get(room(code))).exists) return false;
        tx.set(room(code), {
          'hostUid': uid,
          'phase': 'lobby',
          'round': 0,
          'matchups': [],
          'byeHistory': [],
          'winner': null,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return true;
      });
      if (created) {
        await _addPlayer(code);
        return code;
      }
    }
    throw Exception('Could not allocate a room code. Try again.');
  }

  Future<void> joinRoom(String code) async {
    if (!(await room(code).get()).exists) throw Exception('No room with that code.');
    await _addPlayer(code);
  }

  Future<void> _addPlayer(String code) => room(code)
      .collection('players')
      .doc(uid)
      .set({'name': name, 'joinedAt': FieldValue.serverTimestamp()});

  Future<void> setPhase(String code, String phase) => room(code).update({'phase': phase});

  // ---- ideas ----------------------------------------------------------

  Future<void> addIdea(String code, String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    await room(code).collection('ideas').add({
      'text': t,
      'authorUid': uid,
      'authorName': name,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteIdea(String code, String id) =>
      room(code).collection('ideas').doc(id).delete();

  // ---- bracket --------------------------------------------------------

  ({List<Json> matchups, List<String> byes}) _buildRound(
      List<Json> entrants, List<String> byeHistory) {
    final pool = [...entrants]..shuffle();
    final byes = [...byeHistory];
    final matchups = <Json>[];
    Json? byePick;
    if (pool.length.isOdd) {
      final eligible = pool.where((o) => !byes.contains(o['id'])).toList();
      byePick = (eligible.isEmpty ? pool : eligible).first;
      pool.remove(byePick);
      byes.add(byePick['id'] as String);
    }
    for (var i = 0; i < pool.length; i += 2) {
      matchups.add({'a': pool[i], 'b': pool[i + 1]});
    }
    if (byePick != null) matchups.add({'a': byePick, 'b': null});
    return (matchups: matchups, byes: byes);
  }

  Future<void> startVoting(String code) async {
    final ideas = await room(code).collection('ideas').get();
    final options =
        ideas.docs.map((d) => <String, dynamic>{'id': d.id, 'text': d.data()['text']}).toList();
    if (options.length < 2) throw Exception('Add at least 2 ideas before voting.');
    final r = _buildRound(options, const []);
    await room(code).update({
      'phase': 'vote',
      'round': 1,
      'matchups': r.matchups,
      'byeHistory': r.byes,
      'winner': null,
    });
  }

  Future<void> castVote(String code, int round, int match, String choiceId) =>
      room(code).collection('votes').doc('${round}_${match}_${uid}').set({
        'round': round,
        'match': match,
        'choice': choiceId,
        'uid': uid,
      });

  Future<void> closeRound(String code) async {
    final ref = room(code);
    final data = (await ref.get()).data()!;
    final round = data['round'] as int;
    final matchups =
        (data['matchups'] as List).map((m) => Map<String, dynamic>.from(m)).toList();
    final votes = (await ref.collection('votes').where('round', isEqualTo: round).get())
        .docs
        .map((d) => d.data())
        .toList();

    final rnd = Random();
    final winners = <Json>[];
    for (var i = 0; i < matchups.length; i++) {
      final a = Map<String, dynamic>.from(matchups[i]['a']);
      if (matchups[i]['b'] == null) {
        winners.add(a);
        continue;
      }
      final b = Map<String, dynamic>.from(matchups[i]['b']);
      final forMatch = votes.where((v) => v['match'] == i);
      final ca = forMatch.where((v) => v['choice'] == a['id']).length;
      final cb = forMatch.where((v) => v['choice'] == b['id']).length;
      winners.add(ca == cb ? (rnd.nextBool() ? a : b) : (ca > cb ? a : b));
    }

    if (winners.length == 1) {
      await ref.update({'phase': 'results', 'winner': winners.first});
    } else {
      final next = _buildRound(winners, List<String>.from(data['byeHistory'] ?? []));
      await ref.update({
        'round': round + 1,
        'matchups': next.matchups,
        'byeHistory': next.byes,
      });
    }
  }

  Future<void> resetGame(String code) async {
    final ref = room(code);
    final batch = _db.batch();
    for (final col in ['ideas', 'votes']) {
      for (final d in (await ref.collection(col).get()).docs) {
        batch.delete(d.reference);
      }
    }
    batch.update(ref, {
      'phase': 'suggest',
      'round': 0,
      'matchups': [],
      'byeHistory': [],
      'winner': null,
    });
    await batch.commit();
  }
}