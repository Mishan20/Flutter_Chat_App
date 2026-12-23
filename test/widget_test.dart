import 'package:flutter_test/flutter_test.dart';
import 'package:mi_chat_app/models/user_model.dart';

void main() {
  test('UserModel parses JSON safely', () {
    final user = UserModel.fromJson({
      'id': '123',
      'email': 'test@example.com',
      'name': 'Ishan',
      'avatar_url': '',
      'bio': 'Hello',
      'is_online': true,
      'last_seen': '2026-01-01T10:00:00Z',
    });

    expect(user.id, '123');
    expect(user.name, 'Ishan');
    expect(user.isOnline, true);
  });
}
