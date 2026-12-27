import 'dart:convert';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';
import 'package:meta/meta.dart';
import 'package:uuid/uuid.dart';

import 'profile_secrets.dart';

/// Persists [Profile]s and their [Instance]s, splitting secret material out
/// of the plaintext store.
///
/// Storage split:
///
/// * **Hive** (`profilesBox`) holds one JSON entry per profile, keyed by
///   `profile.id`. Each instance inside is written with its auth secrets
///   **redacted** - the auth discriminator and any non-secret field
///   (username) survive, but api keys / passwords / tokens are blanked.
/// * **Secure storage** (Android Keystore) holds the full auth JSON per
///   instance, keyed `instance:<id>:auth`.
///
/// On load the two are recombined. If the secret is missing (e.g., the user
/// restored a backup that excluded secure storage), the instance still loads
/// with blank credentials and the UI can prompt for re-entry rather than
/// crashing.
class ProfileRepository {
  ProfileRepository({
    required Box<String> profilesBox,
    required Box<String> settingsBox,
    required AtriumSecureStorage secrets,
    Uuid? uuid,
  })  : _profiles = profilesBox,
        _settings = settingsBox,
        _secrets = secrets,
        _uuid = uuid ?? const Uuid();

  final Box<String> _profiles;
  final Box<String> _settings;
  final AtriumSecureStorage _secrets;
  final Uuid _uuid;

  static const String _activeProfileKey = 'activeProfileId';

  /// All profiles, with secrets rehydrated. Order is insertion order.
  Future<List<Profile>> getProfiles() async {
    final List<Profile> result = <Profile>[];
    for (final String raw in _profiles.values) {
      final Profile redacted =
          Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      result.add(await _rehydrate(redacted));
    }
    return result;
  }

  /// A single profile by id, or null.
  Future<Profile?> getProfile(String id) async {
    final String? raw = _profiles.get(id);
    if (raw == null) {
      return null;
    }
    return _rehydrate(
      Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>),
    );
  }

  /// Creates a new, empty profile and returns it.
  Future<Profile> createProfile(String name) async {
    final Profile profile = Profile(id: _uuid.v4(), name: name);
    await saveProfile(profile);
    return profile;
  }

  /// Writes [profile] in full: redacted JSON to Hive, secrets to the keystore.
  Future<void> saveProfile(Profile profile) async {
    for (final Instance instance in profile.instances) {
      await _writeSecret(instance);
    }
    final Profile redacted = profile.copyWith(
      instances: profile.instances.map(_redactInstance).toList(),
    );
    await _profiles.put(profile.id, jsonEncode(redacted.toJson()));
  }

  /// Deletes a profile and every secret belonging to its instances.
  Future<void> deleteProfile(String id) async {
    final Profile? profile = await getProfile(id);
    if (profile != null) {
      for (final Instance instance in profile.instances) {
        await _secrets.delete(_authKey(instance.id));
      }
    }
    await _profiles.delete(id);
    if (getActiveProfileId() == id) {
      await setActiveProfileId(_profiles.keys.cast<String>().firstOrNull);
    }
  }

  /// Adds or replaces an instance within a profile (matched by instance id).
  Future<void> upsertInstance(String profileId, Instance instance) async {
    final Profile? profile = await getProfile(profileId);
    if (profile == null) {
      throw StateError('No profile with id $profileId');
    }
    final List<Instance> next = List<Instance>.of(profile.instances);
    final int idx = next.indexWhere((Instance i) => i.id == instance.id);
    if (idx >= 0) {
      next[idx] = instance;
    } else {
      next.add(instance);
    }
    await saveProfile(profile.copyWith(instances: next));
  }

  /// Replaces several instances of a profile (matched by id) in one write.
  /// Instances whose id isn't in the profile yet are appended.
  ///
  /// Used where one change spans instances, such as moving a link from one
  /// Bazarr to another.
  Future<void> upsertInstances(
    String profileId,
    List<Instance> changed,
  ) async {
    if (changed.isEmpty) {
      return;
    }
    final Profile? profile = await getProfile(profileId);
    if (profile == null) {
      throw StateError('No profile with id $profileId');
    }
    final List<Instance> next = List<Instance>.of(profile.instances);
    for (final Instance instance in changed) {
      final int idx = next.indexWhere((Instance i) => i.id == instance.id);
      if (idx >= 0) {
        next[idx] = instance;
      } else {
        next.add(instance);
      }
    }
    await saveProfile(profile.copyWith(instances: next));
  }

  /// Removes an instance and its secret from a profile.
  ///
  /// Links other instances hold to it are dropped too, which puts them back
  /// on automatic rather than leaving them pointing at nothing.
  Future<void> deleteInstance(String profileId, String instanceId) async {
    final Profile? profile = await getProfile(profileId);
    if (profile == null) {
      return;
    }
    await _secrets.delete(_authKey(instanceId));
    final List<Instance> next = profile.instances
        .where((Instance i) => i.id != instanceId)
        .map((Instance i) => _withoutLinksTo(i, instanceId))
        .toList();
    await saveProfile(profile.copyWith(instances: next));
  }

  /// Mints a fresh instance id. Callers building a new [Instance] use this so
  /// the id is stable from creation (it keys the secret store).
  String newInstanceId() => _uuid.v4();

  String? getActiveProfileId() => _settings.get(_activeProfileKey);

  Future<void> setActiveProfileId(String? id) async {
    if (id == null) {
      await _settings.delete(_activeProfileKey);
    } else {
      await _settings.put(_activeProfileKey, id);
    }
  }

  /// Serializes a profile to shareable JSON.
  ///
  /// When [includeSecrets] is false (the default), auth material is redacted
  /// so the export is safe to post in a forum or commit to a dotfiles repo.
  String exportProfile(Profile profile, {bool includeSecrets = false}) {
    final Profile out = includeSecrets
        ? profile
        : profile.copyWith(
            instances: profile.instances.map(_redactInstance).toList(),
          );
    return const JsonEncoder.withIndent('  ').convert(out.toJson());
  }

  /// Imports a profile from [json]. Fresh ids are minted for the profile and
  /// every instance so an import never collides with existing entries, and
  /// secrets (if present in the JSON) land in the keystore.
  Future<Profile> importProfile(String json) async {
    final Profile incoming =
        Profile.fromJson(jsonDecode(json) as Map<String, dynamic>);
    final Profile reIded = prepareImport(incoming, _uuid.v4);
    await saveProfile(reIded);
    return reIded;
  }

  /// Fresh ids for [incoming] and its instances. "Use client certificate"
  /// starts off on every imported instance: a profile file must not choose
  /// where this phone's certificate goes.
  ///
  /// Links between the imported instances follow them to their new ids. A
  /// link to an instance that isn't part of the import, or to an id that
  /// several imported instances share, is dropped, so that side goes back to
  /// automatic.
  @visibleForTesting
  static Profile prepareImport(Profile incoming, String Function() newId) {
    final String profileId = newId();
    // Every instance gets its own id, even when a hand-edited file repeats
    // one; otherwise two instances would share a keystore entry.
    final List<String> freshIds = <String>[
      for (final Instance _ in incoming.instances) newId(),
    ];
    final Map<String, int> idCounts = <String, int>{};
    for (final Instance i in incoming.instances) {
      idCounts[i.id] = (idCounts[i.id] ?? 0) + 1;
    }
    final Map<String, String> newIds = <String, String>{
      for (int n = 0; n < incoming.instances.length; n++)
        if (idCounts[incoming.instances[n].id] == 1)
          incoming.instances[n].id: freshIds[n],
    };
    return incoming.copyWith(
      id: profileId,
      instances: <Instance>[
        for (int n = 0; n < incoming.instances.length; n++)
          incoming.instances[n].copyWith(
            id: freshIds[n],
            links: _remapLinks(incoming.instances[n].links, newIds),
            useClientCertificate: false,
          ),
      ],
    );
  }

  static Map<String, String> _remapLinks(
    Map<String, String> links,
    Map<String, String> newIds,
  ) =>
      <String, String>{
        for (final MapEntry<String, String> e in links.entries)
          if (e.value == Instance.linkNone)
            e.key: e.value
          else if (newIds[e.value] case final String id)
            e.key: id,
      };

  static Instance _withoutLinksTo(Instance instance, String instanceId) {
    if (!instance.links.containsValue(instanceId)) {
      return instance;
    }
    return instance.copyWith(
      links: <String, String>{
        for (final MapEntry<String, String> e in instance.links.entries)
          if (e.value != instanceId) e.key: e.value,
      },
    );
  }

  String _authKey(String instanceId) => ProfileSecrets.authKey(instanceId);

  Future<void> _writeSecret(Instance instance) =>
      ProfileSecrets(_secrets).writeAuth(instance);

  Future<Profile> _rehydrate(Profile redacted) =>
      ProfileSecrets(_secrets).rehydrate(redacted);

  Instance _redactInstance(Instance instance) =>
      ProfileSecrets.redactInstance(instance);
}
