/// Formatting helpers and Material Symbols Rounded category icon lookups.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../l10n/app_localizations.dart';

/// Formats a byte count into human-readable units (B, KiB, MiB, GiB).
String formatBytes(int bytes, {String unknownLabel = '—'}) {
  if (bytes < 0) return unknownLabel;
  const double kib = 1024;
  const double mib = kib * 1024;
  const double gib = mib * 1024;
  if (bytes >= gib) {
    return '${(bytes / gib).toStringAsFixed(2)} GiB';
  }
  if (bytes >= mib) {
    return '${(bytes / mib).toStringAsFixed(2)} MiB';
  }
  if (bytes >= kib) {
    return '${(bytes / kib).toStringAsFixed(1)} KiB';
  }
  return '$bytes B';
}

/// Formats a transfer rate in bytes per second.
String formatSpeed(int bytesPerSec) {
  if (bytesPerSec <= 0) return '—';
  return '${formatBytes(bytesPerSec)}/s';
}

/// Formats remaining time in seconds as HH:MM:SS or MM:SS.
String formatEta(int seconds) {
  if (seconds < 0) return '—';
  if (seconds == 0) return '00:00';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  if (h > 0) {
    return '${h}h ${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// Formats an ISO-8601 timestamp concisely (absolute date + time).
String formatTimestamp(String iso) {
  if (iso.isEmpty) return '—';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  return DateFormat('yyyy-MM-dd HH:mm').format(parsed.toLocal());
}

/// Formats an ISO-8601 timestamp as a human-readable relative time for the
/// Last try column (e.g. "Just now", "5 min ago", "2 hr ago", "3d ago").
String formatRelativeTime(
  String iso,
  AppLocalizations l10n, {
  DateTime? now,
}) {
  if (iso.isEmpty) return '—';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  final ref = (now ?? DateTime.now()).toLocal();
  final diff = ref.difference(local);
  if (diff.isNegative || diff.inSeconds < 60) {
    return l10n.timeJustNow;
  }
  if (diff.inMinutes < 60) {
    return l10n.timeMinutesAgo(diff.inMinutes);
  }
  if (diff.inHours < 24) {
    return l10n.timeHoursAgo(diff.inHours);
  }
  if (diff.inDays < 7) {
    return l10n.timeDaysAgo(diff.inDays);
  }
  return DateFormat('MMM d').format(local);
}

/// Extracts the clean host (or magnet label) from a download URL for subtitles.
String extractUrlHost(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.toLowerCase().startsWith('magnet:')) {
    return 'BitTorrent (magnet)';
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return '';
  return uri.host;
}

/// Formats download or segment status using localized strings.
String formatStatusLabel(String status, AppLocalizations l10n) {
  switch (status) {
    case 'downloading':
      return l10n.statusDownloading;
    case 'pausing':
      return l10n.statusPausing;
    case 'paused':
      return l10n.statusPaused;
    case 'cancelling':
      return l10n.statusCancelling;
    case 'cancelled':
    case 'canceled':
      return l10n.statusCancelled;
    case 'queued':
      return l10n.statusQueued;
    case 'completed':
    case 'done':
      return l10n.statusCompleted;
    case 'error':
      return l10n.statusError;
    case 'running':
      return l10n.statusRunning;
    case 'pending':
      return l10n.statusPending;
    default:
      return status;
  }
}

/// Returns the localized display name for an internal category identifier.
String formatCategoryLabel(String category, AppLocalizations l10n) {
  switch (category) {
    case 'Compressed':
      return l10n.categoryCompressed;
    case 'Documents':
      return l10n.categoryDocuments;
    case 'Music':
      return l10n.categoryMusic;
    case 'Programs':
      return l10n.categoryPrograms;
    case 'Video':
      return l10n.categoryVideo;
    case 'General':
      return l10n.categoryGeneral;
    default:
      return category;
  }
}

/// Infers a download category from a file name extension.
String categoryForFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0 || dot == fileName.length - 1) return 'General';
  final ext = fileName.substring(dot + 1).toLowerCase();
  const compressed = {'zip', 'rar', '7z', 'tar', 'gz', 'iso'};
  const documents = {
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'epub',
  };
  const music = {'mp3', 'flac', 'wav', 'aac', 'ogg', 'm4a'};
  const programs = {'exe', 'msi', 'apk', 'dmg', 'deb', 'rpm'};
  const video = {'mp4', 'mkv', 'avi', 'mov', 'webm', 'flv', 'ts'};
  if (compressed.contains(ext)) return 'Compressed';
  if (documents.contains(ext)) return 'Documents';
  if (music.contains(ext)) return 'Music';
  if (programs.contains(ext)) return 'Programs';
  if (video.contains(ext)) return 'Video';
  return 'General';
}

/// Returns a Material Symbols Rounded icon representing the file category.
IconData iconForCategory(String category) {
  switch (category) {
    case 'Compressed':
      return Symbols.folder_zip_rounded;
    case 'Documents':
      return Symbols.description_rounded;
    case 'Music':
      return Symbols.audio_file_rounded;
    case 'Programs':
      return Symbols.apps_rounded;
    case 'Video':
      return Symbols.video_file_rounded;
    default:
      return Symbols.draft_rounded;
  }
}

/// Returns true if [raw] looks like an HTTP(S) URL suitable for auto-fill.
bool looksLikeUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.contains('\n') || trimmed.contains(' ')) {
    return false;
  }
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
