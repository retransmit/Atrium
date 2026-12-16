import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter_test/flutter_test.dart';

/// A profile file from someone else must not decide where this phone's
/// client certificate goes, so imported instances start with the switch off.
void main() {
  test('an imported instance starts with the client certificate off', () {
    const Profile incoming = Profile(
      id: 'theirs',
      name: 'Shared',
      instances: <Instance>[
        Instance(
          id: 'i1',
          name: 'Sonarr',
          kind: ServiceKind.sonarr,
          localUrl: 'https://sonarr.example.com',
          externalUrl: '',
          urlMode: UrlMode.auto,
          auth: InstanceAuth.apiKey(apiKey: ''),
          useClientCertificate: true,
          allowSelfSignedCerts: true,
        ),
      ],
    );
    int n = 0;
    final Profile imported =
        ProfileRepository.prepareImport(incoming, () => 'new-${n++}');

    expect(imported.id, 'new-0');
    expect(imported.instances.single.id, 'new-1');
    expect(imported.instances.single.useClientCertificate, isFalse);
    expect(imported.instances.single.allowSelfSignedCerts, isTrue,
        reason: 'only the certificate grant is reset');
  });
}
