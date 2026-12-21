import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Exporting local Git changes so someone else (a maintainer, a reviewer) can
/// inspect them without this application.
///
/// The primary format is a standard unified-diff `.patch` compatible with
/// `git apply`. Review metadata goes in `# ` comment headers before the first
/// diff block so patch tools ignore it. Optional renderings: a self-contained
/// `.html` page and `.md` (for tickets and wikis).
class ReviewFileChange {
  const ReviewFileChange({
    required this.path,
    required this.statusCode,
    required this.diff,
    this.note,
  });

  final String path;

  /// Short Git status (`M`, `A`, `D`, `R`, `??`, etc.).
  final String statusCode;

  /// Unified diff of this file (`git diff` format, may be partial).
  final String diff;

  /// Extra information shown next to the file, e.g. "staged" or "partial".
  final String? note;
}

class ReviewSkippedItem {
  const ReviewSkippedItem(this.path, this.reason);
  final String path;
  final String reason;
}

class ReviewExport {
  const ReviewExport({
    required this.files,
    required this.createdAt,
    this.title = '',
    this.description = '',
    this.author = '',
    this.repoName = '',
    this.branch = '',
    this.baseSha,
    this.skipped = const [],
  });

  final String title;
  final String description;
  final String author;
  final DateTime createdAt;
  final String repoName;
  final String branch;
  final String? baseSha;
  final List<ReviewFileChange> files;
  final List<ReviewSkippedItem> skipped;

  ReviewExport copyWith({
    String? title,
    String? description,
    List<ReviewFileChange>? files,
    List<ReviewSkippedItem>? skipped,
  }) => ReviewExport(
    files: files ?? this.files,
    createdAt: createdAt,
    title: title ?? this.title,
    description: description ?? this.description,
    author: author,
    repoName: repoName,
    branch: branch,
    baseSha: baseSha,
    skipped: skipped ?? this.skipped,
  );

  String get displayTitle => title.trim().isNotEmpty
      ? title.trim()
      : 'Changes in ${repoName.isEmpty ? 'repository' : repoName}';
}

/// Added / removed line counts of one file diff.
class ReviewFileStats {
  const ReviewFileStats(this.added, this.removed, {this.isBinary = false});
  final int added;
  final int removed;
  final bool isBinary;
}

ReviewFileStats reviewFileStats(ReviewFileChange file) {
  final parsed = UnifiedDiffParser.parse(file.diff);
  if (parsed.isEmpty) return const ReviewFileStats(0, 0);
  var added = 0;
  var removed = 0;
  var isBinary = false;
  for (final df in parsed) {
    if (df.isBinary) isBinary = true;
    for (final h in df.hunks) {
      for (final l in h.lines) {
        if (l.type == DiffLineType.added) added++;
        if (l.type == DiffLineType.removed) removed++;
      }
    }
  }
  return ReviewFileStats(added, removed, isBinary: isBinary);
}

String _two(int v) => v.toString().padLeft(2, '0');

String _formatDate(DateTime d) {
  final off = d.timeZoneOffset;
  final sign = off.isNegative ? '-' : '+';
  final oh = _two(off.inHours.abs());
  final om = _two(off.inMinutes.abs() % 60);
  return '${d.year}-${_two(d.month)}-${_two(d.day)} '
      '${_two(d.hour)}:${_two(d.minute)} $sign$oh:$om';
}

/// Default file name (without extension) for an export.
String suggestedReviewFileBaseName(ReviewExport e) {
  final d = e.createdAt;
  final name = e.repoName
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final shortSha = e.baseSha != null && e.baseSha!.length >= 7
      ? e.baseSha!.substring(0, 7)
      : e.baseSha;
  return [
    'review',
    if (name.isNotEmpty) name,
    if (shortSha != null && shortSha.isNotEmpty) shortSha,
    '${d.year}${_two(d.month)}${_two(d.day)}-${_two(d.hour)}${_two(d.minute)}',
  ].join('-');
}

String _statsLabel(ReviewFileStats s) =>
    s.isBinary ? 'binary' : '+${s.added} -${s.removed}';

List<String> _metadataLines(ReviewExport e) => [
  if (e.author.isNotEmpty) 'Author:      ${e.author}',
  'Date:        ${_formatDate(e.createdAt)}',
  if (e.branch.isNotEmpty) 'Branch:      ${e.branch}',
  if (e.baseSha != null && e.baseSha!.isNotEmpty) 'Base:        ${e.baseSha}',
];

/// The `.patch` export: commented header + concatenated unified diffs.
String buildReviewPatch(ReviewExport e) {
  final h = <String>[
    'Review: ${e.displayTitle}',
    ..._metadataLines(e),
    if (e.description.trim().isNotEmpty) ...[
      '',
      'Description:',
      for (final l in e.description.trim().split('\n')) '  ${l.trimRight()}',
    ],
    '',
    'Files (${e.files.length}):',
    for (final f in e.files)
      '  ${f.statusCode}  ${f.path}  (${_statsLabel(reviewFileStats(f))}'
          '${f.note == null ? '' : '; ${f.note}'})',
    if (e.skipped.isNotEmpty) ...[
      '',
      'Not included:',
      for (final s in e.skipped) '  ${s.path}: ${s.reason}',
    ],
    '',
    'Apply from the repository root with:  git apply <this file>',
    'Created with Smart Git Client.',
  ];
  final out = StringBuffer();
  for (final line in h) {
    out.writeln(line.isEmpty ? '#' : '# $line');
  }
  out.writeln();
  for (final f in e.files) {
    out.write(f.diff);
    if (!f.diff.endsWith('\n')) out.writeln();
  }
  return out.toString();
}

/// Markdown export with one ```diff block per file.
String buildReviewMarkdown(ReviewExport e) {
  final out = StringBuffer()
    ..writeln('# Review: ${_mdInline(e.displayTitle)}')
    ..writeln();
  for (final line in _metadataLines(e)) {
    final i = line.indexOf(':');
    out.writeln(
      '- **${line.substring(0, i)}:** ${_mdInline(line.substring(i + 1).trim())}',
    );
  }
  if (e.description.trim().isNotEmpty) {
    out
      ..writeln()
      ..writeln(e.description.trim());
  }
  out
    ..writeln()
    ..writeln('## Files (${e.files.length})')
    ..writeln();
  for (final f in e.files) {
    out.writeln(
      '- `${f.statusCode}` `${f.path}` (${_statsLabel(reviewFileStats(f))}'
      '${f.note == null ? '' : '; ${f.note}'})',
    );
  }
  if (e.skipped.isNotEmpty) {
    out
      ..writeln()
      ..writeln('**Not included:**')
      ..writeln();
    for (final s in e.skipped) {
      out.writeln('- `${s.path}`: ${_mdInline(s.reason)}');
    }
  }
  out
    ..writeln()
    ..writeln('## Changes');
  for (final f in e.files) {
    final body = f.diff.endsWith('\n') ? f.diff : '${f.diff}\n';
    final fence = _fenceFor(body);
    out
      ..writeln()
      ..writeln('### `${f.path}`')
      ..writeln()
      ..writeln('${fence}diff')
      ..write(body)
      ..writeln(fence);
  }
  return out.toString();
}

String _fenceFor(String content) {
  var longest = 0;
  for (final m in RegExp('`+').allMatches(content)) {
    if (m.group(0)!.length > longest) longest = m.group(0)!.length;
  }
  return '`' * (longest >= 3 ? longest + 1 : 3);
}

String _mdInline(String s) => s
    .replaceAll('\n', ' ')
    .replaceAllMapped(RegExp(r'([\\`*_<>\[\]])'), (m) => '\\${m[1]}');

String _html(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

const _css = '''
:root{--bg:#fff;--fg:#1f2328;--muted:#656d76;--border:#d0d7de;--head:#f6f8fa;
--add:#e6ffec;--addn:#ccffd8;--del:#ffebe9;--deln:#ffd7d5;--hunk:#ddf4ff;--hunkfg:#0969da}
@media (prefers-color-scheme:dark){:root{--bg:#0d1117;--fg:#e6edf3;--muted:#8b949e;
--border:#30363d;--head:#161b22;--add:#12261e;--addn:#1a4a2e;--del:#25171c;--deln:#4f1d22;
--hunk:#121d2f;--hunkfg:#79c0ff}}
body{background:var(--bg);color:var(--fg);font:14px/1.5 -apple-system,"Segoe UI",
Helvetica,Arial,sans-serif;margin:0;padding:24px;max-width:1200px}
h1{font-size:22px;margin:0 0 8px}h2{font-size:17px;margin:28px 0 8px}
.meta{color:var(--muted);margin:0 0 12px}.meta div{margin:2px 0}
.desc{white-space:pre-wrap;border-left:3px solid var(--border);padding:4px 12px;margin:12px 0}
table.files{border-collapse:collapse}table.files td{padding:2px 12px 2px 0}
.st{font-weight:700;font-family:ui-monospace,Menlo,Consolas,monospace}
.a{color:#1a7f37}.r{color:#cf222e}.note{color:var(--muted)}
.file{border:1px solid var(--border);border-radius:6px;margin:16px 0;overflow:hidden}
.fh{background:var(--head);padding:8px 12px;border-bottom:1px solid var(--border);
font-family:ui-monospace,Menlo,Consolas,monospace;font-weight:600}
table.diff{border-collapse:collapse;width:100%;font:12px/1.45 ui-monospace,Menlo,Consolas,monospace}
table.diff td{padding:0 8px;vertical-align:top;white-space:pre-wrap;word-break:break-all}
td.n{width:1%;min-width:36px;text-align:right;color:var(--muted);user-select:none;white-space:nowrap}
tr.add td{background:var(--add)}tr.add td.n{background:var(--addn)}
tr.del td{background:var(--del)}tr.del td.n{background:var(--deln)}
tr.hunk td{background:var(--hunk);color:var(--hunkfg)}
.empty{padding:8px 12px;color:var(--muted)}
''';

/// Self-contained HTML page (inline CSS, no scripts or external resources).
String buildReviewHtml(ReviewExport e) {
  final out = StringBuffer()
    ..writeln('<!DOCTYPE html>')
    ..writeln('<html lang="en"><head><meta charset="utf-8">')
    ..writeln(
      '<meta name="viewport" content="width=device-width, initial-scale=1">',
    )
    ..writeln('<title>Review: ${_html(e.displayTitle)}</title>')
    ..writeln('<style>$_css</style></head><body>')
    ..writeln('<h1>Review: ${_html(e.displayTitle)}</h1>')
    ..writeln('<div class="meta">');
  for (final line in _metadataLines(e)) {
    out.writeln('<div>${_html(line)}</div>');
  }
  out.writeln('</div>');
  if (e.description.trim().isNotEmpty) {
    out.writeln('<div class="desc">${_html(e.description.trim())}</div>');
  }

  out
    ..writeln('<h2>Files (${e.files.length})</h2>')
    ..writeln('<table class="files">');
  for (final (i, f) in e.files.indexed) {
    final s = reviewFileStats(f);
    out.writeln(
      '<tr><td class="st">${_html(f.statusCode)}</td>'
      '<td><a href="#f$i">${_html(f.path)}</a></td>'
      '<td>${s.isBinary ? 'binary' : '<span class="a">+${s.added}</span> '
                '<span class="r">-${s.removed}</span>'}</td>'
      '<td class="note">${_html(f.note ?? '')}</td></tr>',
    );
  }
  out.writeln('</table>');
  if (e.skipped.isNotEmpty) {
    out.writeln('<p class="note">Not included:</p><ul class="note">');
    for (final s in e.skipped) {
      out.writeln('<li>${_html(s.path)}: ${_html(s.reason)}</li>');
    }
    out.writeln('</ul>');
  }

  for (final (i, f) in e.files.indexed) {
    final parsed = UnifiedDiffParser.parse(f.diff);
    final isBinary = parsed.any((d) => d.isBinary);
    final hunks = [for (final d in parsed) ...d.hunks];
    out.writeln(
      '<div class="file" id="f$i"><div class="fh">'
      '${_html(f.statusCode)} ${_html(f.path)}'
      '${f.note == null ? '' : ' <span class="note">(${_html(f.note!)})</span>'}'
      '</div>',
    );
    if (isBinary) {
      out.writeln('<div class="empty">Binary file: content not shown.</div>');
    } else if (hunks.isEmpty) {
      out.writeln('<div class="empty">No text changes.</div>');
    } else {
      out.writeln('<table class="diff">');
      for (final h in hunks) {
        out.writeln(
          '<tr class="hunk"><td class="n"></td><td class="n"></td>'
          '<td>${_html(h.header)}</td></tr>',
        );
        for (final l in h.lines) {
          final (cls, mark) = switch (l.type) {
            DiffLineType.added => ('add', '+'),
            DiffLineType.removed => ('del', '-'),
            DiffLineType.context || DiffLineType.header => ('ctx', ' '),
          };
          final text = l.text.endsWith('\r')
              ? l.text.substring(0, l.text.length - 1)
              : l.text;
          out.writeln(
            '<tr class="$cls"><td class="n">${l.oldLineNumber ?? ''}</td>'
            '<td class="n">${l.newLineNumber ?? ''}</td>'
            '<td>${_html('$mark$text')}</td></tr>',
          );
        }
      }
      out.writeln('</table>');
    }
    out.writeln('</div>');
  }
  out.writeln('</body></html>');
  return out.toString();
}
