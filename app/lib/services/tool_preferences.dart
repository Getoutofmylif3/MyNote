import 'dart:convert';

import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:material_leap/material_leap.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Default quick colors for Pen & Highlighter.
const List<int> kDefaultPenQuickColors = [
  0xFF1A1A1A, // Ink Black
  0xFF1E62D0, // GoodNotes Blue
  0xFFDC2626, // Crimson Red
  0xFF16A34A, // Emerald Green
  0xFF7C3AED, // Royal Purple
];

const List<int> kDefaultHighlighterQuickColors = [
  0x78FFE047, // Warm Yellow
  0x785EEAD4, // Mint Cyan
  0x78FDA4AF, // Rose Pink
  0x7886EFAC, // Soft Green
  0x78FDBA74, // Soft Orange
];

class UserColorPalette {
  final String id;
  final String name;
  final List<int> colors;
  final bool isDefault;

  const UserColorPalette({
    required this.id,
    required this.name,
    required this.colors,
    this.isDefault = false,
  });

  UserColorPalette copyWith({
    String? name,
    List<int>? colors,
  }) => UserColorPalette(
    id: id,
    name: name ?? this.name,
    colors: colors ?? this.colors,
    isDefault: isDefault,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'colors': colors,
    'isDefault': isDefault,
  };

  factory UserColorPalette.fromJson(Map<String, dynamic> json) {
    final rawColors = json['colors'];
    return UserColorPalette(
      id: (json['id'] as String?) ?? createUniqueId(),
      name: (json['name'] as String?) ?? 'Bảng màu',
      colors: rawColors is List
          ? rawColors.whereType<num>().map((e) => e.toInt()).toList()
          : const [],
      isDefault: (json['isDefault'] as bool?) ?? false,
    );
  }
}

/// Persists global user tool settings (pen, highlighter, eraser, etc.) and custom
/// color palettes across all notes, surviving note switches and note deletions.
class GlobalToolPreferencesService extends ChangeNotifier {
  GlobalToolPreferencesService._();

  static final GlobalToolPreferencesService instance =
      GlobalToolPreferencesService._();

  static const _toolsKey = 'mynote_global_tools_v1';
  static const _penPalettesKey = 'mynote_pen_palettes_v1';
  static const _highlighterPalettesKey = 'mynote_highlighter_palettes_v1';
  static const _activePenPaletteKey = 'mynote_active_pen_palette_v1';
  static const _activeHighlighterPaletteKey =
      'mynote_active_highlighter_palette_v1';
  static const _eraserAutoDeselectKey = 'mynote_eraser_auto_deselect_v1';

  static const String defaultPaletteId = '__default__';

  SharedPreferences? _prefs;
  final Map<String, Map<String, dynamic>> _savedToolJsonBySlot = {};
  List<UserColorPalette> _penPalettes = _buildDefaultPenPalettes();
  List<UserColorPalette> _highlighterPalettes =
      _buildDefaultHighlighterPalettes();
  String _activePenPaletteId = defaultPaletteId;
  String _activeHighlighterPaletteId = defaultPaletteId;
  bool _eraserAutoDeselect = false;
  bool _initialized = false;

  bool get eraserAutoDeselect => _eraserAutoDeselect;

  void setEraserAutoDeselect(bool value) {
    if (_eraserAutoDeselect == value) return;
    _eraserAutoDeselect = value;
    final prefs = _prefs;
    if (prefs != null) {
      prefs.setBool(_eraserAutoDeselectKey, value);
    } else {
      SharedPreferences.getInstance().then((p) {
        _prefs = p;
        p.setBool(_eraserAutoDeselectKey, value);
      });
    }
    notifyListeners();
  }

  static List<UserColorPalette> _buildDefaultPenPalettes() => const [
    UserColorPalette(
      id: defaultPaletteId,
      name: 'Mặc định',
      colors: kDefaultPenQuickColors,
      isDefault: true,
    ),
  ];

  static List<UserColorPalette> _buildDefaultHighlighterPalettes() => const [
    UserColorPalette(
      id: defaultPaletteId,
      name: 'Mặc định',
      colors: kDefaultHighlighterQuickColors,
      isDefault: true,
    ),
  ];

  void init(SharedPreferences prefs) {
    _prefs = prefs;
    if (_initialized) return;
    _initialized = true;
    _loadFromPrefs(prefs);
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    init(prefs);
  }

  void _loadFromPrefs(SharedPreferences prefs) {
    try {
      final rawTools = prefs.getString(_toolsKey);
      if (rawTools != null && rawTools.isNotEmpty) {
        final decoded = jsonDecode(rawTools);
        if (decoded is Map) {
          _savedToolJsonBySlot.clear();
          for (final entry in decoded.entries) {
            if (entry.key is String && entry.value is Map) {
              _savedToolJsonBySlot[entry.key as String] =
                  Map<String, dynamic>.from(entry.value as Map);
            }
          }
        }
      }
    } catch (_) {}

    _penPalettes = _decodePalettes(
      prefs.getString(_penPalettesKey),
      _buildDefaultPenPalettes(),
    );
    _highlighterPalettes = _decodePalettes(
      prefs.getString(_highlighterPalettesKey),
      _buildDefaultHighlighterPalettes(),
    );

    final activePen = prefs.getString(_activePenPaletteKey);
    if (activePen != null && _penPalettes.any((p) => p.id == activePen)) {
      _activePenPaletteId = activePen;
    } else {
      _activePenPaletteId = _penPalettes.first.id;
    }

    final activeHl = prefs.getString(_activeHighlighterPaletteKey);
    if (activeHl != null &&
        _highlighterPalettes.any((p) => p.id == activeHl)) {
      _activeHighlighterPaletteId = activeHl;
    } else {
      _activeHighlighterPaletteId = _highlighterPalettes.first.id;
    }
    _eraserAutoDeselect = prefs.getBool(_eraserAutoDeselectKey) ?? false;
  }

  List<UserColorPalette> _decodePalettes(
    String? raw,
    List<UserColorPalette> fallback,
  ) {
    if (raw == null || raw.isEmpty) return List.of(fallback);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final parsed = decoded
            .whereType<Map>()
            .map((e) => UserColorPalette.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.colors.isNotEmpty || !p.isDefault)
            .toList();
        if (parsed.isNotEmpty) {
          if (!parsed.any((p) => p.id == defaultPaletteId)) {
            parsed.insert(0, fallback.first);
          }
          return parsed;
        }
      }
    } catch (_) {}
    return List.of(fallback);
  }

  static String? slotForTool(Tool tool) {
    return switch (tool) {
      PenTool _ when isHighlighterTool(tool) => 'highlighter',
      PenTool _ => 'pen',
      EraserTool _ => 'eraser',
      LabelTool _ => 'label',
      ShapeTool _ => 'shape',
      SelectTool _ => 'select',
      _ => null,
    };
  }

  Tool? _decodeSlotTool(String slot, {String? keepId}) {
    final jsonMap = _savedToolJsonBySlot[slot];
    if (jsonMap == null) return null;
    try {
      final tool = Tool.fromJson(Map<String, dynamic>.from(jsonMap));
      return keepId == null ? tool : tool.copyWith(id: keepId);
    } catch (_) {
      return null;
    }
  }

  /// Saves tool settings globally from the given tool list so any new/other note
  /// inherits these exact settings.
  void saveTools(Iterable<Tool> tools) {
    var changed = false;
    final seenSlots = <String>{};
    for (final tool in tools) {
      final slot = slotForTool(tool);
      if (slot == null || !seenSlots.add(slot)) continue;
      try {
        final normalized = tool.copyWith(id: slot).toJson();
        final encoded = jsonEncode(normalized);
        final decoded = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
        final existing = _savedToolJsonBySlot[slot];
        if (existing == null || jsonEncode(existing) != encoded) {
          _savedToolJsonBySlot[slot] = decoded;
          changed = true;
        }
      } catch (_) {}
    }
    if (!changed) return;
    _persistTools();
  }

  /// Saves a single updated tool globally (used immediately by sliders/pickers).
  void saveSingleTool(Tool tool) {
    final slot = slotForTool(tool);
    if (slot == null) return;
    try {
      final normalized = tool.copyWith(id: slot).toJson();
      final encoded = jsonEncode(normalized);
      final decoded = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
      _savedToolJsonBySlot[slot] = decoded;
      _persistTools();
    } catch (_) {}
  }

  void _persistTools() {
    try {
      final encoded = jsonEncode(_savedToolJsonBySlot);
      final prefs = _prefs;
      if (prefs == null) {
        SharedPreferences.getInstance().then((p) {
          _prefs = p;
          p.setString(_toolsKey, encoded);
        });
        return;
      }
      prefs.setString(_toolsKey, encoded);
    } catch (_) {}
  }

  /// Applies saved global tool settings to a single newly created tool.
  Tool applyToTool(Tool tool) {
    final slot = slotForTool(tool);
    if (slot == null) return tool;
    return _decodeSlotTool(slot, keepId: tool.id ?? createUniqueId()) ?? tool;
  }

  /// Applies saved global tool settings to a tool list when loading/creating any note.
  List<Tool> applyToTools(List<Tool> tools) {
    if (_savedToolJsonBySlot.isEmpty) return List.of(tools);
    final appliedSlots = <String>{};
    final result = <Tool>[];
    for (final tool in tools) {
      final slot = slotForTool(tool);
      if (slot != null && appliedSlots.add(slot)) {
        result.add(
          _decodeSlotTool(slot, keepId: tool.id ?? 'global_$slot') ?? tool,
        );
      } else {
        result.add(tool);
      }
    }
    // Ensure saved pen & highlighter exist cleanly when switching notes
    for (final importantSlot in const ['pen', 'highlighter', 'eraser']) {
      if (!appliedSlots.contains(importantSlot) &&
          _savedToolJsonBySlot.containsKey(importantSlot)) {
        final decoded = _decodeSlotTool(
          importantSlot,
          keepId: 'global_$importantSlot',
        );
        if (decoded != null) {
          result.add(decoded);
        }
      }
    }
    return result;
  }

  DocumentInfo applyToInfo(DocumentInfo info) {
    if (_savedToolJsonBySlot.isEmpty) return info;
    return info.copyWith(tools: applyToTools(info.tools));
  }

  NoteData applyToDocument(NoteData document) {
    if (_savedToolJsonBySlot.isEmpty) return document;
    final info = document.getInfo() ?? DocumentDefaults.createInfo();
    return document.setInfo(applyToInfo(info));
  }

  // ---- Color Palettes API ----

  List<UserColorPalette> palettesFor({required bool isHighlighter}) =>
      List.unmodifiable(isHighlighter ? _highlighterPalettes : _penPalettes);

  UserColorPalette activePalette({required bool isHighlighter}) {
    final list = isHighlighter ? _highlighterPalettes : _penPalettes;
    final activeId = isHighlighter
        ? _activeHighlighterPaletteId
        : _activePenPaletteId;
    return list.firstWhere(
      (p) => p.id == activeId,
      orElse: () => list.first,
    );
  }

  /// Quick colors shown on the toolbar pill (up to 6 swatches from active palette).
  List<SRGBColor> quickColorsFor({required bool isHighlighter}) {
    final palette = activePalette(isHighlighter: isHighlighter);
    final colors = palette.colors;
    if (colors.isEmpty) {
      return [
        for (final c
            in (isHighlighter
                ? kDefaultHighlighterQuickColors
                : kDefaultPenQuickColors))
          SRGBColor(c),
      ];
    }
    return [
      for (final raw in colors.take(7))
        SRGBColor(
          isHighlighter
              ? (0x78000000 | (raw & 0x00FFFFFF))
              : (0xFF000000 | (raw & 0x00FFFFFF)),
        ),
    ];
  }

  Future<void> setActivePalette(
    String paletteId, {
    required bool isHighlighter,
  }) async {
    await ensureInitialized();
    final list = isHighlighter ? _highlighterPalettes : _penPalettes;
    if (!list.any((p) => p.id == paletteId)) return;
    if (isHighlighter) {
      _activeHighlighterPaletteId = paletteId;
      await _prefs?.setString(_activeHighlighterPaletteKey, paletteId);
    } else {
      _activePenPaletteId = paletteId;
      await _prefs?.setString(_activePenPaletteKey, paletteId);
    }
    notifyListeners();
  }

  Future<UserColorPalette> createPalette(
    String name, {
    required bool isHighlighter,
    List<int>? initialColors,
  }) async {
    await ensureInitialized();
    final trimmed = name.trim();
    final palette = UserColorPalette(
      id: createUniqueId(),
      name: trimmed.isEmpty ? 'Bảng màu mới' : trimmed,
      colors: List.of(initialColors ?? const []),
      isDefault: false,
    );
    if (isHighlighter) {
      _highlighterPalettes = [..._highlighterPalettes, palette];
      _activeHighlighterPaletteId = palette.id;
      await _persistPalettes(isHighlighter: true);
    } else {
      _penPalettes = [..._penPalettes, palette];
      _activePenPaletteId = palette.id;
      await _persistPalettes(isHighlighter: false);
    }
    notifyListeners();
    return palette;
  }

  Future<void> renamePalette(
    String paletteId,
    String newName, {
    required bool isHighlighter,
  }) async {
    await ensureInitialized();
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final list = isHighlighter ? _highlighterPalettes : _penPalettes;
    final updated = [
      for (final p in list)
        if (p.id == paletteId && !p.isDefault) p.copyWith(name: trimmed) else p,
    ];
    if (isHighlighter) {
      _highlighterPalettes = updated;
    } else {
      _penPalettes = updated;
    }
    await _persistPalettes(isHighlighter: isHighlighter);
    notifyListeners();
  }

  Future<void> deletePalette(
    String paletteId, {
    required bool isHighlighter,
  }) async {
    await ensureInitialized();
    final list = isHighlighter ? _highlighterPalettes : _penPalettes;
    final updated = list
        .where((p) => p.id != paletteId || p.isDefault)
        .toList();
    if (isHighlighter) {
      _highlighterPalettes = updated;
      if (_activeHighlighterPaletteId == paletteId) {
        _activeHighlighterPaletteId = updated.first.id;
      }
    } else {
      _penPalettes = updated;
      if (_activePenPaletteId == paletteId) {
        _activePenPaletteId = updated.first.id;
      }
    }
    await _persistPalettes(isHighlighter: isHighlighter);
    notifyListeners();
  }

  Future<void> addColorToPalette(
    String paletteId,
    SRGBColor color, {
    required bool isHighlighter,
  }) async {
    await ensureInitialized();
    final normalized = isHighlighter
        ? (0x78000000 | (color.value & 0x00FFFFFF))
        : (0xFF000000 | (color.value & 0x00FFFFFF));
    final list = isHighlighter ? _highlighterPalettes : _penPalettes;
    final updated = [
      for (final p in list)
        if (p.id == paletteId)
          p.copyWith(
            colors: [
              for (final existing in p.colors)
                if ((existing & 0x00FFFFFF) != (normalized & 0x00FFFFFF))
                  existing,
              normalized,
            ],
          )
        else
          p,
    ];
    if (isHighlighter) {
      _highlighterPalettes = updated;
    } else {
      _penPalettes = updated;
    }
    await _persistPalettes(isHighlighter: isHighlighter);
    notifyListeners();
  }

  Future<void> removeColorFromPalette(
    String paletteId,
    int colorValue, {
    required bool isHighlighter,
  }) async {
    await ensureInitialized();
    final list = isHighlighter ? _highlighterPalettes : _penPalettes;
    final updated = [
      for (final p in list)
        if (p.id == paletteId)
          p.copyWith(
            colors: p.colors
                .where((c) => (c & 0x00FFFFFF) != (colorValue & 0x00FFFFFF))
                .toList(),
          )
        else
          p,
    ];
    if (isHighlighter) {
      _highlighterPalettes = updated;
    } else {
      _penPalettes = updated;
    }
    await _persistPalettes(isHighlighter: isHighlighter);
    notifyListeners();
  }

  Future<void> _persistPalettes({required bool isHighlighter}) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    if (isHighlighter) {
      await prefs.setString(
        _highlighterPalettesKey,
        jsonEncode(_highlighterPalettes.map((p) => p.toJson()).toList()),
      );
      await prefs.setString(
        _activeHighlighterPaletteKey,
        _activeHighlighterPaletteId,
      );
    } else {
      await prefs.setString(
        _penPalettesKey,
        jsonEncode(_penPalettes.map((p) => p.toJson()).toList()),
      );
      await prefs.setString(_activePenPaletteKey, _activePenPaletteId);
    }
  }
}
