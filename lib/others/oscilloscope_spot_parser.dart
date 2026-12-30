import 'package:fl_chart/fl_chart.dart';

const String _number = r'-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?';

// Matches "(x, y)", "FlSpot(x, y)" and "(x, y, xError, yError)", the form
// FlSpot.toString() writes into CSV and TXT files. The error parts are "null"
// for oscilloscope spots, so they are matched as any text, not as numbers.
final RegExp _spotPattern = RegExp(
  '(?:FlSpot)?\\(\\s*($_number)\\s*,\\s*($_number)(?:\\s*,[^,()]*){0,2}\\s*\\)',
);

/// Reads the points of one channel from a saved oscilloscope frame.
///
/// [data] is either a list of points (FlSpot or [x, y]) or the text that a CSV
/// or TXT file holds for that channel.
List<FlSpot> parseOscilloscopeSpots(dynamic data) {
  if (data is Iterable) {
    return data
        .map((spot) {
          if (spot is FlSpot) return spot;
          if (spot is Iterable) {
            final coordinates = spot.toList();
            if (coordinates.length >= 2) {
              final x = double.tryParse(coordinates[0].toString());
              final y = double.tryParse(coordinates[1].toString());
              if (x != null && y != null) return FlSpot(x, y);
            }
          }
          return null;
        })
        .whereType<FlSpot>()
        .toList();
  }

  if (data is! String) return [];

  return _spotPattern.allMatches(data).map((match) {
    return FlSpot(double.parse(match.group(1)!), double.parse(match.group(2)!));
  }).toList();
}

/// Reads the points of every channel from a saved oscilloscope frame.
List<List<FlSpot>> parseOscilloscopeSpotLists(dynamic data) {
  if (data is Map) {
    return data.values.map(parseOscilloscopeSpots).toList();
  }
  if (data is Iterable && data is! String) {
    return data.map(parseOscilloscopeSpots).toList();
  }
  if (data is! String) return [];

  return data.split(RegExp(r'\],\s*\[')).map(parseOscilloscopeSpots).toList();
}
