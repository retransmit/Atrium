import 'dart:convert';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';

/// Splits a profile's secrets from the rest, and puts them back.
///
/// The redacted form keeps each instance's auth discriminator and username,
/// which are not secret, and blanks API keys, passwords and tokens. Those
/// live in secure storage under `instance:<id>:auth`.
class ProfileSecrets {
  ProfileSecrets(this._secrets);

  final AtriumSecureStorage _secrets;

  /// The secure-storage key holding an instance's full auth.
  static String authKey(String instanceId) => 'instance:$instanceId:auth';

  /// [profile] with every instance's secrets blanked.
  static Profile redact(Profile profile) => profile.copyWith(
        instances: profile.instances.map(redactInstance).toList(),
      );

  static Instance redactInstance(Instance instance) =>
      instance.copyWith(auth: _redactAuth(instance.auth));

  /// Blanks secret fields while keeping the discriminator (and username,
  /// which is not itself a secret) so the Hive copy never holds credentials.
  static InstanceAuth _redactAuth(InstanceAuth auth) => switch (auth) {
        InstanceAuthApiKey() => const InstanceAuth.apiKey(apiKey: ''),
        InstanceAuthUserPass(:final String username) =>
          InstanceAuth.userPass(username: username, password: ''),
        InstanceAuthPlex() => const InstanceAuth.plexToken(token: ''),
        InstanceAuthCookie(:final String username) =>
          InstanceAuth.cookieLogin(username: username, password: ''),
      };

  /// Saves [instance]'s full auth to secure storage.
  Future<void> writeAuth(Instance instance) => _secrets.write(
        authKey(instance.id),
        jsonEncode(instance.auth.toJson()),
      );

  /// [redacted] with each instance's secrets read back from secure storage.
  /// An instance whose secret is missing keeps its blank credentials.
  Future<Profile> rehydrate(Profile redacted) async {
    final List<Instance> instances = <Instance>[];
    for (final Instance instance in redacted.instances) {
      final String? secretJson = await _secrets.read(authKey(instance.id));
      if (secretJson == null) {
        instances.add(instance);
        continue;
      }
      final InstanceAuth auth = InstanceAuth.fromJson(
        jsonDecode(secretJson) as Map<String, dynamic>,
      );
      instances.add(instance.copyWith(auth: auth));
    }
    return redacted.copyWith(instances: instances);
  }
}
