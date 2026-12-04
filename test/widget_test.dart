// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:async';

import 'package:chatterbox_app/models/chat_models.dart';
import 'package:chatterbox_app/providers/app_providers.dart';
import 'package:chatterbox_app/screens/home_screen.dart';
import 'package:chatterbox_app/services/chat_repository.dart';
import 'package:chatterbox_app/services/group_rules.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class _FakeUserMetadata extends Fake implements firebase_auth.UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 1, 1);
}

class _FakeUser extends Fake implements firebase_auth.User {
  _FakeUser(this._uid);

  final String _uid;

  @override
  String get uid => _uid;

  @override
  String? get displayName => 'Test User';

  @override
  String? get email => 'test@example.com';

  @override
  firebase_auth.UserMetadata get metadata => _FakeUserMetadata();
}

class _FakeSnapshotMetadata extends Fake implements SnapshotMetadata {
  _FakeSnapshotMetadata({this.fromCache = false});

  final bool fromCache;

  @override
  bool get isFromCache => fromCache;
}

// ignore: subtype_of_sealed_class
class _FakeQueryDocumentSnapshot extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocumentSnapshot(this._id, this._data);

  final String _id;
  final Map<String, dynamic> _data;

  @override
  String get id => _id;

  @override
  Map<String, dynamic> data() => _data;
}

class _FakeQuerySnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnapshot(this._docs, {bool isFromCache = false})
    : _metadata = _FakeSnapshotMetadata(fromCache: isFromCache);

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs;
  final SnapshotMetadata _metadata;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => _docs;

  @override
  SnapshotMetadata get metadata => _metadata;
}

class _FakeChatRepository extends Fake implements ChatRepository {
  final controller =
      StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast();

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> watchMessages(String roomId) =>
      controller.stream;

  @override
  Future<void> markRead({required String roomId, required String uid}) async {}
}

class _FakeChatProvider extends ChangeNotifier
    with Fake
    implements ChatProvider {
  _FakeChatProvider(this._rooms);

  final List<ChatRoom> _rooms;

  @override
  List<ChatRoom> get rooms => _rooms;

  @override
  bool get isLoading => false;

  @override
  bool get isLoadingMore => false;

  @override
  bool get isSaving => false;

  @override
  bool get hasMore => false;

  @override
  String? get error => null;
}

void main() {
  test('direct room IDs are deterministic regardless of UID order', () {
    expect(ChatRepository.directRoomId('user-b', 'user-a'), 'user-a_user-b');
    expect(ChatRepository.directRoomId('user-a', 'user-b'), 'user-a_user-b');
  });

  test('a user cannot create a direct room with themselves', () {
    expect(
      () => ChatRepository.directRoomId('user-a', 'user-a'),
      throwsArgumentError,
    );
  });

  test('MessageProvider places null-timestamp message at index 0 (bottom)', () async {
    final repo = _FakeChatRepository();
    addTearDown(repo.controller.close);

    final provider = MessageProvider(repo);
    addTearDown(provider.dispose);

    provider.setUser(_FakeUser('uid-1'));
    const room = ChatRoom(
      id: 'uid-1_uid-2',
      type: ChatType.direct,
      participants: ['uid-1', 'uid-2'],
      participantNames: {'uid-1': 'Alice', 'uid-2': 'Bob'},
      adminIds: [],
      createdBy: 'uid-1',
      lastMessage: '',
      lastMessageId: '',
      lastSenderId: '',
      unreadCounts: {'uid-1': 0, 'uid-2': 0},
      readOnly: false,
    );

    await provider.openRoom(room);

    repo.controller.add(
      _FakeQuerySnapshot([
        _FakeQueryDocumentSnapshot('older', {
          'senderId': 'uid-2',
          'senderName': 'Bob',
          'text': 'Older',
          'kind': 'text',
          'timestamp': DateTime(2026, 10, 1, 10, 0),
        }),
        _FakeQueryDocumentSnapshot('pending', {
          'senderId': 'uid-1',
          'senderName': 'Alice',
          'text': 'Just sent',
          'kind': 'text',
          'timestamp': null,
        }),
        _FakeQueryDocumentSnapshot('newer', {
          'senderId': 'uid-2',
          'senderName': 'Bob',
          'text': 'Newer',
          'kind': 'text',
          'timestamp': DateTime(2026, 10, 1, 10, 5),
        }),
      ]),
    );

    await Future<void>.delayed(Duration.zero);

    expect(provider.messages.map((m) => m.id).toList(), [
      'pending',
      'newer',
      'older',
    ]);
  });

  testWidgets(
    'ChatsTab renders time formatting (today/yesterday/date) and unread badges',
    (tester) async {
      final now = DateTime.now();
      final todayTime = DateTime(now.year, now.month, now.day, 14, 30);
      final yesterdayTime = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 1));
      final olderTime = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 5));

      const currentUser = AppUser(
        uid: 'uid-1',
        name: 'Alice',
        email: 'alice@example.com',
      );

      final chatProvider = _FakeChatProvider([
        ChatRoom(
          id: 'room-today',
          type: ChatType.direct,
          participants: const ['uid-1', 'uid-2'],
          participantNames: const {'uid-1': 'Alice', 'uid-2': 'Bob'},
          adminIds: const [],
          createdBy: 'uid-1',
          lastMessage: 'Hi there',
          lastMessageId: 'm1',
          lastSenderId: 'uid-2',
          lastMessageAt: todayTime,
          unreadCounts: const {'uid-1': 5, 'uid-2': 0},
          readOnly: false,
        ),
        ChatRoom(
          id: 'room-yesterday',
          type: ChatType.group,
          participants: const ['uid-1', 'uid-2', 'uid-3'],
          participantNames: const {
            'uid-1': 'Alice',
            'uid-2': 'Bob',
            'uid-3': 'Cara',
          },
          groupName: 'Project Team',
          adminIds: const ['uid-1'],
          createdBy: 'uid-1',
          lastMessage: 'Lots of updates',
          lastMessageId: 'm2',
          lastSenderId: 'uid-2',
          lastMessageAt: yesterdayTime,
          unreadCounts: const {'uid-1': 120, 'uid-2': 0, 'uid-3': 0},
          readOnly: false,
        ),
        ChatRoom(
          id: 'room-older',
          type: ChatType.direct,
          participants: const ['uid-1', 'uid-3'],
          participantNames: const {'uid-1': 'Alice', 'uid-3': 'Cara'},
          adminIds: const [],
          createdBy: 'uid-1',
          lastMessage: 'See you',
          lastMessageId: 'm3',
          lastSenderId: 'uid-1',
          lastMessageAt: olderTime,
          unreadCounts: const {'uid-1': 0, 'uid-3': 0},
          readOnly: false,
        ),
      ]);

      await tester.pumpWidget(
        ChangeNotifierProvider<ChatProvider>.value(
          value: chatProvider,
          child: MaterialApp(
            home: Scaffold(
              body: ChatsTab(currentUser: currentUser, onOpenChat: (_) {}),
            ),
          ),
        ),
      );

      expect(find.text(DateFormat.jm().format(todayTime)), findsOneWidget);
      expect(find.text('5'), findsOneWidget);

      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);

      expect(find.text(DateFormat('MMM d').format(olderTime)), findsOneWidget);
      expect(find.text('0'), findsNothing);
    },
  );

  group('nextGroupMembership', () {
    test('non-admin leaves: keeps existing admin and stays writable', () {
      final result = nextGroupMembership(
        participants: const ['u1', 'u2', 'u3'],
        adminIds: const ['u1'],
        targetUid: 'u2',
      );

      expect(result.participants, ['u1', 'u3']);
      expect(result.adminIds, ['u1']);
      expect(result.readOnly, isFalse);
    });

    test('admin leaves with others remaining: oldest remaining becomes admin', () {
      final result = nextGroupMembership(
        participants: const ['u1', 'u2', 'u3'],
        adminIds: const ['u1'],
        targetUid: 'u1',
      );

      expect(result.participants, ['u2', 'u3']);
      expect(result.adminIds, ['u2']);
      expect(result.readOnly, isFalse);
    });

    test('last member leaves: group becomes read-only with no admins', () {
      final result = nextGroupMembership(
        participants: const ['u1'],
        adminIds: const ['u1'],
        targetUid: 'u1',
      );

      expect(result.participants, isEmpty);
      expect(result.adminIds, isEmpty);
      expect(result.readOnly, isTrue);
    });

    test('removing an admin: removes them from admins and promotes if empty', () {
      final withRemainingAdmin = nextGroupMembership(
        participants: const ['u1', 'u2', 'u3'],
        adminIds: const ['u1', 'u2'],
        targetUid: 'u2',
        promoteOldestOnAdminExit: false,
      );
      expect(withRemainingAdmin.participants, ['u1', 'u3']);
      expect(withRemainingAdmin.adminIds, ['u1']);
      expect(withRemainingAdmin.readOnly, isFalse);

      final withNoRemainingAdmin = nextGroupMembership(
        participants: const ['u1', 'u2'],
        adminIds: const ['u2'],
        targetUid: 'u2',
        promoteOldestOnAdminExit: false,
      );
      expect(withNoRemainingAdmin.participants, ['u1']);
      expect(withNoRemainingAdmin.adminIds, ['u1']);
      expect(withNoRemainingAdmin.readOnly, isFalse);
    });

    test('removing a non-admin: preserves adminIds and remaining order', () {
      final result = nextGroupMembership(
        participants: const ['u1', 'u2', 'u3'],
        adminIds: const ['u1'],
        targetUid: 'u3',
        promoteOldestOnAdminExit: false,
      );

      expect(result.participants, ['u1', 'u2']);
      expect(result.adminIds, ['u1']);
      expect(result.readOnly, isFalse);
    });
  });
}
