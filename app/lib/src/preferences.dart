import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

enum ThemeSource {
  system,
  preset,
  customImage,
}

enum PaletteStyle {
  material,
  vivid,
  highContrast,
  candyPop,
  jolly,
  oneHue,
  chroma,
  ultraContrast,
}

/// App-wide, non-secret preferences persisted in the settings Hive box.
@immutable
class Preferences {
  const Preferences({
    this.themeMode = ThemeMode.system,
    this.biometricEnabled = false,
    this.fontFamily,
    this.themeSource = ThemeSource.system,
    this.paletteStyle = PaletteStyle.material,
    this.customSeedColorHex,
    this.customImagePath,
    this.customImageColorsCsv,
    this.calendarShowUnmonitored = false,
    this.calendarListView = false,
    this.localSavedAddresses = const <String>[],
    this.externalSavedAddresses = const <String>[],
    this.defaultLocalAddress,
    this.defaultExternalAddress,
    this.lastLocalAddress,
    this.lastExternalAddress,
  });

  final ThemeMode themeMode;
  final bool biometricEnabled;
  final String? fontFamily;
  final ThemeSource themeSource;
  final PaletteStyle paletteStyle;
  final String? customSeedColorHex;
  final String? customImagePath;
  final String? customImageColorsCsv;

  /// Whether the calendar asks Sonarr and Radarr for unmonitored releases
  /// as well as monitored ones.
  final bool calendarShowUnmonitored;

  /// Whether the calendar renders in list view rather than monthly grid view.
  final bool calendarListView;

  /// Base addresses (origins, no port — see `saved_addresses.dart`) the user
  /// keeps for quick addition of new services, split by local vs external.
  final List<String> localSavedAddresses;
  final List<String> externalSavedAddresses;

  /// The address pre-filled when adding a service, when set.
  final String? defaultLocalAddress;
  final String? defaultExternalAddress;

  /// The address used by the most recently saved service, per kind.
  final String? lastLocalAddress;
  final String? lastExternalAddress;

  Preferences copyWith({
    ThemeMode? themeMode,
    bool? biometricEnabled,
    String? Function()? fontFamily,
    ThemeSource? themeSource,
    PaletteStyle? paletteStyle,
    String? Function()? customSeedColorHex,
    String? Function()? customImagePath,
    String? Function()? customImageColorsCsv,
    bool? calendarShowUnmonitored,
    bool? calendarListView,
    List<String>? localSavedAddresses,
    List<String>? externalSavedAddresses,
    String? Function()? defaultLocalAddress,
    String? Function()? defaultExternalAddress,
    String? Function()? lastLocalAddress,
    String? Function()? lastExternalAddress,
  }) =>
      Preferences(
        themeMode: themeMode ?? this.themeMode,
        biometricEnabled: biometricEnabled ?? this.biometricEnabled,
        fontFamily: fontFamily != null ? fontFamily() : this.fontFamily,
        themeSource: themeSource ?? this.themeSource,
        paletteStyle: paletteStyle ?? this.paletteStyle,
        customSeedColorHex: customSeedColorHex != null
            ? customSeedColorHex()
            : this.customSeedColorHex,
        customImagePath:
            customImagePath != null ? customImagePath() : this.customImagePath,
        customImageColorsCsv: customImageColorsCsv != null
            ? customImageColorsCsv()
            : this.customImageColorsCsv,
        calendarShowUnmonitored:
            calendarShowUnmonitored ?? this.calendarShowUnmonitored,
        calendarListView: calendarListView ?? this.calendarListView,
        localSavedAddresses:
            localSavedAddresses ?? this.localSavedAddresses,
        externalSavedAddresses:
            externalSavedAddresses ?? this.externalSavedAddresses,
        defaultLocalAddress: defaultLocalAddress != null
            ? defaultLocalAddress()
            : this.defaultLocalAddress,
        defaultExternalAddress: defaultExternalAddress != null
            ? defaultExternalAddress()
            : this.defaultExternalAddress,
        lastLocalAddress: lastLocalAddress != null
            ? lastLocalAddress()
            : this.lastLocalAddress,
        lastExternalAddress: lastExternalAddress != null
            ? lastExternalAddress()
            : this.lastExternalAddress,
      );
}

/// The settings [Box]. Overridden in `main()` once Hive is open.
final Provider<Box<String>> settingsBoxProvider = Provider<Box<String>>((
  Ref ref,
) {
  throw UnimplementedError('settingsBoxProvider must be overridden in main()');
});

final NotifierProvider<PreferencesController, Preferences> preferencesProvider =
    NotifierProvider<PreferencesController, Preferences>(
  PreferencesController.new,
);

class PreferencesController extends Notifier<Preferences> {
  static const String _themeKey = 'pref.themeMode';
  static const String _biometricKey = 'pref.biometricEnabled';
  static const String _fontFamilyKey = 'pref.fontFamily';
  static const String _themeSourceKey = 'pref.themeSource';
  static const String _customSeedColorHexKey = 'pref.customSeedColorHex';
  static const String _customImagePathKey = 'pref.customImagePath';
  static const String _customImageColorsCsvKey = 'pref.customImageColorsCsv';
  static const String _paletteStyleKey = 'pref.paletteStyle';
  static const String _calendarShowUnmonitoredKey =
      'pref.calendarShowUnmonitored';
  static const String _calendarListViewKey = 'pref.calendarListView';
  static const String _localSavedAddressesKey = 'pref.localSavedAddresses';
  static const String _externalSavedAddressesKey =
      'pref.externalSavedAddresses';
  static const String _defaultLocalAddressKey = 'pref.defaultLocalAddress';
  static const String _defaultExternalAddressKey =
      'pref.defaultExternalAddress';
  static const String _lastLocalAddressKey = 'pref.lastLocalAddress';
  static const String _lastExternalAddressKey = 'pref.lastExternalAddress';

  Box<String> get _box => ref.read(settingsBoxProvider);

  @override
  Preferences build() {
    return Preferences(
      themeMode: switch (_box.get(_themeKey)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      biometricEnabled: _box.get(_biometricKey) == 'true',
      fontFamily: _box.get(_fontFamilyKey),
      themeSource: switch (_box.get(_themeSourceKey)) {
        'preset' => ThemeSource.preset,
        'customImage' => ThemeSource.customImage,
        _ => ThemeSource.system,
      },
      paletteStyle: switch (_box.get(_paletteStyleKey)) {
        'material' || 'tonalSpot' => PaletteStyle.material,
        'vivid' || 'content' => PaletteStyle.vivid,
        'highContrast' || 'expressive' => PaletteStyle.highContrast,
        'candyPop' || 'fidelity' => PaletteStyle.candyPop,
        'jolly' || 'fruitSalad' => PaletteStyle.jolly,
        'oneHue' || 'monochrome' => PaletteStyle.oneHue,
        'chroma' || 'neutral' => PaletteStyle.chroma,
        'ultraContrast' || 'rainbow' => PaletteStyle.ultraContrast,
        _ => PaletteStyle.material,
      },
      customSeedColorHex: _box.get(_customSeedColorHexKey),
      customImagePath: _box.get(_customImagePathKey),
      customImageColorsCsv: _box.get(_customImageColorsCsvKey),
      calendarShowUnmonitored:
          _box.get(_calendarShowUnmonitoredKey) == 'true',
      calendarListView: _box.get(_calendarListViewKey) == 'true',
      localSavedAddresses: _decodeAddresses(_box.get(_localSavedAddressesKey)),
      externalSavedAddresses:
          _decodeAddresses(_box.get(_externalSavedAddressesKey)),
      defaultLocalAddress: _box.get(_defaultLocalAddressKey),
      defaultExternalAddress: _box.get(_defaultExternalAddressKey),
      lastLocalAddress: _box.get(_lastLocalAddressKey),
      lastExternalAddress: _box.get(_lastExternalAddressKey),
    );
  }

  Future<void> setCalendarListView(bool listView) async {
    await _box.put(_calendarListViewKey, '$listView');
    state = state.copyWith(calendarListView: listView);
  }

  Future<void> setCalendarShowUnmonitored(bool show) async {
    await _box.put(_calendarShowUnmonitoredKey, '$show');
    state = state.copyWith(calendarShowUnmonitored: show);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _box.put(_themeKey, mode.name);
    state = state.copyWith(themeMode: mode);
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _box.put(_biometricKey, '$enabled');
    state = state.copyWith(biometricEnabled: enabled);
  }

  Future<void> setFontFamily(String? fontFamily) async {
    if (fontFamily == null) {
      await _box.delete(_fontFamilyKey);
    } else {
      await _box.put(_fontFamilyKey, fontFamily);
    }
    state = state.copyWith(fontFamily: () => fontFamily);
  }

  Future<void> setThemeSource(ThemeSource source) async {
    await _box.put(_themeSourceKey, source.name);
    state = state.copyWith(themeSource: source);
  }

  Future<void> setPaletteStyle(PaletteStyle style) async {
    await _box.put(_paletteStyleKey, style.name);
    state = state.copyWith(paletteStyle: style);
  }

  Future<void> setCustomSeedColorHex(String? hex) async {
    if (hex == null) {
      await _box.delete(_customSeedColorHexKey);
    } else {
      await _box.put(_customSeedColorHexKey, hex);
    }
    state = state.copyWith(customSeedColorHex: () => hex);
  }

  Future<void> setCustomImagePath(String? path) async {
    if (path == null) {
      await _box.delete(_customImagePathKey);
    } else {
      await _box.put(_customImagePathKey, path);
    }
    state = state.copyWith(customImagePath: () => path);
  }

  Future<void> setCustomImageColorsCsv(String? csv) async {
    if (csv == null) {
      await _box.delete(_customImageColorsCsvKey);
    } else {
      await _box.put(_customImageColorsCsvKey, csv);
    }
    state = state.copyWith(customImageColorsCsv: () => csv);
  }

  // Base addresses are origins (`scheme://host`), which never contain a
  // comma, so the lists persist as one comma-separated string each.

  static List<String> _decodeAddresses(String? raw) => (raw == null ||
          raw.isEmpty)
      ? const <String>[]
      : raw.split(',').where((String a) => a.isNotEmpty).toList();

  static String _encodeAddresses(List<String> addresses) =>
      addresses.join(',');

  /// Adds [address] to the local list. The first saved local address also
  /// becomes the default, so a fresh install pre-fills straight away.
  Future<void> addLocalSavedAddress(String address) async {
    if (state.localSavedAddresses.contains(address)) {
      return;
    }
    final List<String> next = <String>[...state.localSavedAddresses, address];
    await _box.put(_localSavedAddressesKey, _encodeAddresses(next));
    final bool first = state.localSavedAddresses.isEmpty;
    if (first) {
      await _box.put(_defaultLocalAddressKey, address);
    }
    state = state.copyWith(
      localSavedAddresses: next,
      defaultLocalAddress: first ? () => address : null,
    );
  }

  /// Adds [address] to the external list; see [addLocalSavedAddress].
  Future<void> addExternalSavedAddress(String address) async {
    if (state.externalSavedAddresses.contains(address)) {
      return;
    }
    final List<String> next = <String>[
      ...state.externalSavedAddresses,
      address,
    ];
    await _box.put(_externalSavedAddressesKey, _encodeAddresses(next));
    final bool first = state.externalSavedAddresses.isEmpty;
    if (first) {
      await _box.put(_defaultExternalAddressKey, address);
    }
    state = state.copyWith(
      externalSavedAddresses: next,
      defaultExternalAddress: first ? () => address : null,
    );
  }

  Future<void> removeLocalSavedAddress(String address) async {
    final List<String> next = state.localSavedAddresses
        .where((String a) => a != address)
        .toList();
    await _box.put(_localSavedAddressesKey, _encodeAddresses(next));
    final bool wasDefault = state.defaultLocalAddress == address;
    final bool wasLast = state.lastLocalAddress == address;
    if (wasDefault) {
      await _box.delete(_defaultLocalAddressKey);
    }
    if (wasLast) {
      await _box.delete(_lastLocalAddressKey);
    }
    state = state.copyWith(
      localSavedAddresses: next,
      defaultLocalAddress: wasDefault ? () => null : null,
      lastLocalAddress: wasLast ? () => null : null,
    );
  }

  Future<void> removeExternalSavedAddress(String address) async {
    final List<String> next = state.externalSavedAddresses
        .where((String a) => a != address)
        .toList();
    await _box.put(_externalSavedAddressesKey, _encodeAddresses(next));
    final bool wasDefault = state.defaultExternalAddress == address;
    final bool wasLast = state.lastExternalAddress == address;
    if (wasDefault) {
      await _box.delete(_defaultExternalAddressKey);
    }
    if (wasLast) {
      await _box.delete(_lastExternalAddressKey);
    }
    state = state.copyWith(
      externalSavedAddresses: next,
      defaultExternalAddress: wasDefault ? () => null : null,
      lastExternalAddress: wasLast ? () => null : null,
    );
  }

  /// Sets (or clears, with null) the local address pre-filled when adding a
  /// service. An address outside the saved list is ignored.
  Future<void> setDefaultLocalAddress(String? address) async {
    if (address != null && !state.localSavedAddresses.contains(address)) {
      return;
    }
    if (address == null) {
      await _box.delete(_defaultLocalAddressKey);
    } else {
      await _box.put(_defaultLocalAddressKey, address);
    }
    state = state.copyWith(defaultLocalAddress: () => address);
  }

  /// Sets (or clears, with null) the external default; see
  /// [setDefaultLocalAddress].
  Future<void> setDefaultExternalAddress(String? address) async {
    if (address != null && !state.externalSavedAddresses.contains(address)) {
      return;
    }
    if (address == null) {
      await _box.delete(_defaultExternalAddressKey);
    } else {
      await _box.put(_defaultExternalAddressKey, address);
    }
    state = state.copyWith(defaultExternalAddress: () => address);
  }

  /// Remembers [address] as the last local address a saved service used,
  /// keeping it in the saved list so it stays offered for the next add. The
  /// user's chosen default is left alone.
  Future<void> recordLocalAddressUsed(String address) async {
    final bool known = state.localSavedAddresses.contains(address);
    if (!known) {
      await _box.put(
        _localSavedAddressesKey,
        _encodeAddresses(<String>[...state.localSavedAddresses, address]),
      );
    }
    await _box.put(_lastLocalAddressKey, address);
    state = state.copyWith(
      localSavedAddresses:
          known ? null : <String>[...state.localSavedAddresses, address],
      lastLocalAddress: () => address,
    );
  }

  /// Remembers [address] as the last external address used; see
  /// [recordLocalAddressUsed].
  Future<void> recordExternalAddressUsed(String address) async {
    final bool known = state.externalSavedAddresses.contains(address);
    if (!known) {
      await _box.put(
        _externalSavedAddressesKey,
        _encodeAddresses(<String>[...state.externalSavedAddresses, address]),
      );
    }
    await _box.put(_lastExternalAddressKey, address);
    state = state.copyWith(
      externalSavedAddresses:
          known ? null : <String>[...state.externalSavedAddresses, address],
      lastExternalAddress: () => address,
    );
  }
}
