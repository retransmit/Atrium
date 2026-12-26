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
    this.savedLocalAddress,
    this.savedExternalAddress,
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

  /// The one internal (local) base address (origin, no port — see
  /// `saved_addresses.dart`) used to pre-fill the Local URL field when
  /// adding a service, when set.
  final String? savedLocalAddress;

  /// The one external base address, likewise for the External URL field.
  final String? savedExternalAddress;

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
    String? Function()? savedLocalAddress,
    String? Function()? savedExternalAddress,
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
        savedLocalAddress:
            savedLocalAddress != null ? savedLocalAddress() : this.savedLocalAddress,
        savedExternalAddress: savedExternalAddress != null
            ? savedExternalAddress()
            : this.savedExternalAddress,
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
  static const String _savedLocalAddressKey = 'pref.savedLocalAddress';
  static const String _savedExternalAddressKey = 'pref.savedExternalAddress';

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
      savedLocalAddress: _box.get(_savedLocalAddressKey),
      savedExternalAddress: _box.get(_savedExternalAddressKey),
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

  /// Sets the internal base address pre-filled when adding a service, or
  /// clears it with null. There is exactly one saved address per kind.
  Future<void> setSavedLocalAddress(String? address) async {
    if (address == null) {
      await _box.delete(_savedLocalAddressKey);
    } else {
      await _box.put(_savedLocalAddressKey, address);
    }
    state = state.copyWith(savedLocalAddress: () => address);
  }

  /// Sets the external base address; see [setSavedLocalAddress].
  Future<void> setSavedExternalAddress(String? address) async {
    if (address == null) {
      await _box.delete(_savedExternalAddressKey);
    } else {
      await _box.put(_savedExternalAddressKey, address);
    }
    state = state.copyWith(savedExternalAddress: () => address);
  }
}
