import 'package:dio/dio.dart';

import '../../core/utils/dio_client.dart';
import '../../domain/entities/phonebook_contact.dart';
import '../../presentation/providers/server_provider.dart';
import 'auth_service.dart';

class PhonebookLookupService {
  final AuthService _authService;

  PhonebookLookupService({AuthService? authService}) : _authService = authService ?? AuthService();

  String? _buildBaseUrl() {
    final server = SelectedServer.server;
    if (server == null) return null;

    if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
      return '${server.protocol}://${server.ipAddress}';
    }
    return '${server.protocol}://${server.ipAddress}:${server.port}';
  }

  String? _resolveAvatarUrl(String? rawAvatarUrl, String baseUrl) {
    if (rawAvatarUrl == null) return null;
    final trimmed = rawAvatarUrl.trim();
    if (trimmed.isEmpty) return null;

    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;

    if (parsed.scheme == 'http' || parsed.scheme == 'https') {
      return trimmed;
    }

    if (trimmed.startsWith('/')) {
      return '$baseUrl$trimmed';
    }

    return null;
  }

  /// Lookup a contact by phone number.
  ///
  /// Returns null when the server says the number is invalid, unknown,
  /// or the user is unauthenticated.
  Future<PhonebookContact?> lookupByPhoneNumber(String phoneNumber) async {
    final normalized = phoneNumber.trim();
    if (normalized.isEmpty) return null;

    final baseUrl = _buildBaseUrl();
    if (baseUrl == null) return null;

    final dioClient = DioClient(baseUrl: baseUrl);
    final token = await _authService.getToken();

    try {
      final response = await dioClient.post<Map<String, dynamic>>(
        '/api/phonebook',
        queryParameters: <String, dynamic>{'phone_number': normalized},
        options: Options(
          headers: <String, dynamic>{'Accept': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );

      final body = response.data;
      if (body == null) return null;

      final success = body['success'];
      if (success is bool && success != true) {
        return null;
      }

      final data = body['data'];
      if (data is! Map<String, dynamic>) {
        return null;
      }

      final contact = PhonebookContact.fromJson(data);
      final resolvedAvatar = _resolveAvatarUrl(contact.avatarUrl, baseUrl);

      return PhonebookContact(
        id: contact.id,
        name: contact.name,
        sipUsername: contact.sipUsername,
        avatarUrl: resolvedAvatar,
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 404 || status == 422) {
        return null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
