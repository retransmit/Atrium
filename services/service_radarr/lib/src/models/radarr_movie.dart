import 'package:freezed_annotation/freezed_annotation.dart';

part 'radarr_movie.freezed.dart';
part 'radarr_movie.g.dart';

@freezed
abstract class RadarrMovie with _$RadarrMovie {
  const factory RadarrMovie({
    @Default(0) int id,
    required String title,
    String? sortTitle,
    int? year,
    String? overview,
    String? status,
    String? studio,
    int? runtime,
    String? inCinemas,
    String? physicalRelease,
    String? digitalRelease,
    String? releaseDate,
    @Default(false) bool monitored,
    @Default(false) bool hasFile,
    @Default(0) int sizeOnDisk,
    RadarrRatings? ratings,
    @Default(<RadarrImage>[]) List<RadarrImage> images,
    String? path,
    String? added,
    int? tmdbId,
    String? imdbId,
    String? titleSlug,
    int? movieFileId,
    @Default(<String>[]) List<String> genres,
    String? certification,
    RadarrCollection? collection,
    RadarrLanguage? originalLanguage,
    String? originalTitle,
    bool? isAvailable,
    String? minimumAvailability,
    int? qualityProfileId,
    List<String>? keywords,
    double? popularity,
    @Default(<int>[]) List<int> tags,
    RadarrMovieStatistics? statistics,

    /// The movie's file, with its media info. Read-only: never sent back to
    /// Radarr.
    @JsonKey(includeToJson: false) RadarrMovieFile? movieFile,
  }) = _RadarrMovie;

  factory RadarrMovie.fromJson(Map<String, dynamic> json) =>
      _$RadarrMovieFromJson(json);
}

/// A movie's file, as `GET movie` and `GET movie/{id}` embed it.
@freezed
abstract class RadarrMovieFile with _$RadarrMovieFile {
  const factory RadarrMovieFile({
    @Default(0) int id,
    String? relativePath,
    @Default(0) int size,
    RadarrMediaInfo? mediaInfo,
  }) = _RadarrMovieFile;

  factory RadarrMovieFile.fromJson(Map<String, dynamic> json) =>
      _$RadarrMovieFileFromJson(json);
}

/// The parts of a file's media info the subtitles section reads.
@freezed
abstract class RadarrMediaInfo with _$RadarrMediaInfo {
  const factory RadarrMediaInfo({
    /// Slash-joined audio languages ("English/German").
    String? audioLanguages,
    @JsonKey(fromJson: _toDouble) double? videoFps,
  }) = _RadarrMediaInfo;

  factory RadarrMediaInfo.fromJson(Map<String, dynamic> json) =>
      _$RadarrMediaInfoFromJson(json);
}

double? _toDouble(Object? value) => (value as num?)?.toDouble();

@freezed
abstract class RadarrMovieStatistics with _$RadarrMovieStatistics {
  const factory RadarrMovieStatistics({
    @Default(0) int movieFileCount,
    @Default(0) int sizeOnDisk,
    @Default(<String>[]) List<String> releaseGroups,
    @Default(<RadarrMovieFileQuality>[])
    List<RadarrMovieFileQuality> movieFileQualities,
  }) = _RadarrMovieStatistics;

  factory RadarrMovieStatistics.fromJson(Map<String, dynamic> json) =>
      _$RadarrMovieStatisticsFromJson(json);
}

/// A quality one of a movie's files is in, as its statistics list them.
@freezed
abstract class RadarrMovieFileQuality with _$RadarrMovieFileQuality {
  const factory RadarrMovieFileQuality({
    @Default(0) int id,
    String? name,
  }) = _RadarrMovieFileQuality;

  factory RadarrMovieFileQuality.fromJson(Map<String, dynamic> json) =>
      _$RadarrMovieFileQualityFromJson(json);
}

@freezed
abstract class RadarrRatings with _$RadarrRatings {
  const factory RadarrRatings({
    RadarrRatingValue? imdb,
    RadarrRatingValue? tmdb,
    RadarrRatingValue? rottenTomatoes,
    RadarrRatingValue? trakt,
  }) = _RadarrRatings;

  factory RadarrRatings.fromJson(Map<String, dynamic> json) =>
      _$RadarrRatingsFromJson(json);
}

@freezed
abstract class RadarrRatingValue with _$RadarrRatingValue {
  const factory RadarrRatingValue({
    @Default(0) double value,
    @Default(0) int votes,
    String? type,
  }) = _RadarrRatingValue;

  factory RadarrRatingValue.fromJson(Map<String, dynamic> json) =>
      _$RadarrRatingValueFromJson(json);
}

@freezed
abstract class RadarrImage with _$RadarrImage {
  const factory RadarrImage({
    required String coverType,
    String? remoteUrl,
    String? url,
  }) = _RadarrImage;

  factory RadarrImage.fromJson(Map<String, dynamic> json) =>
      _$RadarrImageFromJson(json);
}

@freezed
abstract class RadarrCollection with _$RadarrCollection {
  const factory RadarrCollection({
    @Default(0) int id,
    String? title,
    int? tmdbId,
    @Default(false) bool monitored,
    @Default(<RadarrImage>[]) List<RadarrImage> images,
    String? overview,
    String? rootFolderPath,
    int? qualityProfileId,
    @Default(false) bool searchOnAdd,
    String? minimumAvailability,
    @Default(0) int missingMovies,
  }) = _RadarrCollection;

  factory RadarrCollection.fromJson(Map<String, dynamic> json) =>
      _$RadarrCollectionFromJson(json);
}

@freezed
abstract class RadarrLanguage with _$RadarrLanguage {
  const factory RadarrLanguage({
    required int id,
    String? name,
  }) = _RadarrLanguage;

  factory RadarrLanguage.fromJson(Map<String, dynamic> json) =>
      _$RadarrLanguageFromJson(json);
}
