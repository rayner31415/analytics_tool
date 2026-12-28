/// Data models for JupyterLab-compatible (.ipynb / nbformat v4.5) notebooks.
class NotebookCellOutput {
  const NotebookCellOutput({
    required this.outputType,
    this.name,
    this.text,
    this.data = const {},
    this.ename,
    this.evalue,
    this.traceback = const [],
    this.executionCount,
  });

  final String outputType; // stream | display_data | execute_result | error
  final String? name; // stdout | stderr
  final String? text;
  final Map<String, dynamic> data; // text/html, image/png, text/plain, ...
  final String? ename;
  final String? evalue;
  final List<String> traceback;
  final int? executionCount;

  static String _joinLines(dynamic raw) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is List) return raw.map((e) => e.toString()).join();
    return raw.toString();
  }

  factory NotebookCellOutput.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    final normalizedData = <String, dynamic>{};
    if (rawData is Map) {
      for (final entry in rawData.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        normalizedData[key] =
            val is List ? val.map((e) => e.toString()).join() : val;
      }
    }

    final rawTb = json['traceback'];
    final tb = rawTb is List
        ? rawTb.map((e) => e.toString()).toList()
        : <String>[];

    return NotebookCellOutput(
      outputType: (json['output_type'] ?? 'stream').toString(),
      name: json['name']?.toString(),
      text: json['text'] != null ? _joinLines(json['text']) : null,
      data: normalizedData,
      ename: json['ename']?.toString(),
      evalue: json['evalue']?.toString(),
      traceback: tb,
      executionCount: json['execution_count'] is int
          ? json['execution_count'] as int
          : int.tryParse('${json['execution_count'] ?? ''}'),
    );
  }

  Map<String, dynamic> toJson() {
    if (outputType == 'stream') {
      return {
        'output_type': 'stream',
        'name': name ?? 'stdout',
        'text': text ?? '',
      };
    }
    if (outputType == 'error') {
      return {
        'output_type': 'error',
        'ename': ename ?? 'Error',
        'evalue': evalue ?? '',
        'traceback': traceback,
      };
    }
    return {
      'output_type': outputType,
      if (outputType == 'execute_result') 'execution_count': executionCount,
      'data': data,
      'metadata': const <String, dynamic>{},
    };
  }
}

class NotebookCell {
  NotebookCell({
    required this.id,
    required this.cellType,
    this.source = '',
    this.widgetTitle = '',
    this.exportToDashboard = true,
    this.executionCount,
    List<NotebookCellOutput>? outputs,
    this.isRunning = false,
    this.durationMs,
  }) : outputs = outputs ?? <NotebookCellOutput>[];

  final String id;
  String cellType; // code | markdown
  String source;
  String widgetTitle;
  bool exportToDashboard;
  int? executionCount;
  List<NotebookCellOutput> outputs;
  bool isRunning;
  double? durationMs;

  factory NotebookCell.fromJson(Map<String, dynamic> json, int index) {
    final rawSrc = json['source'];
    final src = rawSrc is List
        ? rawSrc.map((e) => e.toString()).join()
        : (rawSrc?.toString() ?? '');
    final rawOutputs = json['outputs'];
    final parsedOutputs = rawOutputs is List
        ? rawOutputs
            .whereType<Map>()
            .map((o) => NotebookCellOutput.fromJson(Map<String, dynamic>.from(o)))
            .toList()
        : <NotebookCellOutput>[];
    final meta = json['metadata'] is Map
        ? Map<String, dynamic>.from(json['metadata'] as Map)
        : const <String, dynamic>{};

    final typeStr = (json['cell_type'] ?? 'code').toString();
    return NotebookCell(
      id: (json['id'] ?? 'cell-${index + 1}').toString(),
      cellType: typeStr == 'markdown' ? 'markdown' : 'code',
      source: src,
      widgetTitle: (meta['widget_title'] ?? '').toString(),
      exportToDashboard: meta['export_to_dashboard'] != false,
      executionCount: json['execution_count'] is int
          ? json['execution_count'] as int
          : int.tryParse('${json['execution_count'] ?? ''}'),
      outputs: parsedOutputs,
    );
  }

  Map<String, dynamic> toNbformatJson() {
    final meta = <String, dynamic>{
      if (widgetTitle.trim().isNotEmpty) 'widget_title': widgetTitle.trim(),
      if (!exportToDashboard) 'export_to_dashboard': false,
    };
    if (cellType == 'markdown') {
      return {
        'id': id,
        'cell_type': 'markdown',
        'metadata': meta,
        'source': source,
      };
    }
    return {
      'id': id,
      'cell_type': 'code',
      'metadata': meta,
      'execution_count': executionCount,
      'source': source,
      'outputs': outputs.map((o) => o.toJson()).toList(),
    };
  }
}

class NotebookDoc {
  NotebookDoc({
    required this.id,
    required this.title,
    this.description = '',
    this.kernel = 'python',
    List<NotebookCell>? cells,
    this.ownerEmail = '',
    this.updatedAt,
  }) : cells = cells ?? <NotebookCell>[];

  final int id;
  String title;
  String description;
  String kernel; // python | r
  List<NotebookCell> cells;
  final String ownerEmail;
  final DateTime? updatedAt;

  factory NotebookDoc.fromJson(Map<String, dynamic> json) {
    final nb = json['nbformat_json'];
    final rawCells = nb is Map ? nb['cells'] : null;
    final parsedCells = <NotebookCell>[];
    if (rawCells is List) {
      for (var i = 0; i < rawCells.length; i++) {
        final item = rawCells[i];
        if (item is Map) {
          parsedCells.add(
            NotebookCell.fromJson(Map<String, dynamic>.from(item), i),
          );
        }
      }
    }

    return NotebookDoc(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? 'Notebook').toString(),
      description: (json['description'] ?? '').toString(),
      kernel: (json['kernel'] ?? 'python').toString(),
      cells: parsedCells,
      ownerEmail: (json['owner_email'] ?? '').toString(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toNbformatJson() {
    final kernelspec = kernel == 'r'
        ? {
            'display_name': 'R',
            'language': 'R',
            'name': 'ir',
          }
        : {
            'display_name': 'Python 3',
            'language': 'python',
            'name': 'python3',
          };
    return {
      'nbformat': 4,
      'nbformat_minor': 5,
      'metadata': {
        'kernelspec': kernelspec,
        'language_info': {'name': kernel == 'r' ? 'R' : 'python'},
      },
      'cells': cells.map((c) => c.toNbformatJson()).toList(),
    };
  }
}

