import 'package:cacao_app_prototype/core/time_format.dart';
import 'package:cacao_app_prototype/models/app_alert.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NotificationPreferences & AppUser', () {
    test('defaults allow all alert types and round-trip via map', () {
      const prefs = NotificationPreferences();
      for (final type in AlertType.values) {
        expect(prefs.allows(type), isTrue);
      }

      final updated = prefs.copyWith(lowStock: false, quality: false);
      expect(updated.allows(AlertType.lowStock), isFalse);
      expect(updated.allows(AlertType.quality), isFalse);
      expect(updated.allows(AlertType.requisition), isTrue);
      expect(NotificationPreferences.fromMap(updated.toMap()), updated);
    });

    test('AppUser serializes optional profile fields and supports copyWith', () {
      final createdAt = Timestamp.fromDate(DateTime.utc(2026, 12, 1));
      final user = AppUser(
        uid: 'u1',
        name: 'Maria Santos',
        username: 'maria',
        email: 'maria@coop.test',
        role: UserRole.procurementOfficer,
        createdAt: createdAt,
        phone: '+63 917 555 0100',
        avatarBase64: 'AQID',
        notificationPreferences: const NotificationPreferences(lowStock: false),
      );

      final map = user.toFirestore();
      expect(map['name'], 'Maria Santos');
      expect(map['phone'], '+63 917 555 0100');
      expect(map['avatarBase64'], 'AQID');
      expect(map['notificationPreferences'], {
        'requisitions': true,
        'lowStock': false,
        'fermentation': true,
        'quality': true,
      });

      final cleared = user.copyWith(clearAvatar: true, clearPhone: true);
      expect(cleared.avatarBase64, isNull);
      expect(cleared.phone, isNull);
      expect(cleared.name, 'Maria Santos');
    });
  });

  group('AppAlert', () {
    test('serializes fields and toggles isRead via copyWith', () {
      final createdAt = Timestamp.fromDate(DateTime.utc(2026, 12, 10));
      final alert = AppAlert(
        id: 'a1',
        userId: 'u1',
        type: AlertType.lowStock,
        title: 'Low stock: Dried Beans',
        message: '12 kg left',
        targetType: 'inventoryItem',
        targetId: 'beans-1',
        isRead: false,
        createdAt: createdAt,
      );

      final map = alert.toFirestore();
      expect(map['userId'], 'u1');
      expect(map['type'], 'low_stock');
      expect(map['isRead'], isFalse);
      expect(map['targetType'], 'inventoryItem');
      expect(map['targetId'], 'beans-1');

      final read = alert.copyWith(isRead: true);
      expect(read.isRead, isTrue);
      expect(read.id, 'a1');
    });
  });

  group('formatRelativeTime', () {
    final now = DateTime.utc(2026, 12, 10, 12, 0);

    test('formats seconds, minutes, hours, days, weeks, and older dates', () {
      expect(
        formatRelativeTime(now.subtract(const Duration(seconds: 20)), now: now),
        'Just now',
      );
      expect(
        formatRelativeTime(now.subtract(const Duration(minutes: 15)), now: now),
        '15m ago',
      );
      expect(
        formatRelativeTime(now.subtract(const Duration(hours: 2)), now: now),
        '2h ago',
      );
      expect(
        formatRelativeTime(now.subtract(const Duration(days: 3)), now: now),
        '3d ago',
      );
      expect(
        formatRelativeTime(now.subtract(const Duration(days: 14)), now: now),
        '2w ago',
      );
      expect(
        formatRelativeTime(DateTime.utc(2026, 10, 5), now: now),
        '2026-10-05',
      );
    });
  });
}
