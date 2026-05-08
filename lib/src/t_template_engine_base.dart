import 'dart:io';

typedef FilterFunCallback = String Function(String val, String? arg);

class TTemplateEngine {
  // Partial တွေကို သိမ်းထားမယ့် Map
  final Map<String, String> partials = {};

  // ဖိုင်ထဲကနေ Map ထဲကို လှမ်းဖတ်ထည့်မယ့် Helper
  Future<void> setPartialFile(String name, String filePath) async {
    partials[name] = await File(filePath).readAsString();
  }

  void setPartial(String name, String content) {
    partials[name] = content;
  }

  // filter
  final Map<String, FilterFunCallback> filters = {
    'upper': (val, _) => val.toUpperCase(),
    'lower': (val, _) => val.toLowerCase(),
    'trim': (val, _) => val.trim(),
    'capitalize': (val, _) =>
        val.isEmpty ? "" : val[0].toUpperCase() + val.substring(1),
  };

  String render(String source, Map<String, dynamic> data) {
    String output = source;

    output = _renderPartials(output);
    output = _removeLineComments(output);
    output = _renderLoops(output, data);
    output = _renderIfBlock(output, data);
    output = _renderVariables(output, data);
    output = output
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .join('\n');
    return output;
  }

  String _renderLoops(String source, Map<String, dynamic> data) {
    final regexp = RegExp(
      r'\{\{\s*#(for|each)\s+(\w+)\s+in\s+(\w+)\s*\}\}([\s\S]*?)\{\{\s*/\1\s*\}\}',
      multiLine: true,
      dotAll: true,
    );
    return source.replaceAllMapped(regexp, (match) {
      // final itemKey = match.group(1)!; //each,for
      final itemKey = match.group(2)!;
      final listKey = match.group(3)!;
      final innerTemplate = match.group(4)!;

      final list = data[listKey];
      if (list is List) {
        return list
            .map((item) {
              final Map<String, dynamic> newData = Map.from(data);
              newData[itemKey] = item;
              return render(innerTemplate, newData);
            })
            .join('\n');
      }

      return '';
    });
  }

  String _renderVariables(String source, Map<String, dynamic> data) {
    final regexp = RegExp(
      r'''(\{{2,3})\s*([a-zA-Z0-9._'"]+)\s*(?:\|\s*([\s\S]+?))?\s*(\}{2,3})''',
    );
    return source.replaceAllMapped(regexp, (match) {
      final opener = match.group(1)!;
      final key = match.group(2)!;
      final filterNames = match.group(3);
      String result = _getValues(key, data).toString();
      // filter တွေရှိရင်
      if (filterNames != null) {
        for (var filterName in filterNames.split('|')) {
          filterName = filterName.trim();
          if (filterName.isEmpty) continue;
          // print(filterName);
          // Filter နာမည်နဲ့ Argument ကို ခွဲထုတ်တဲ့ Regex
          final filterMatch = RegExp(
            r"([a-zA-Z0-9_]+)(?:\(\s*([^)]*)\s*\))?",
          ).firstMatch(filterName);

          if (filterMatch != null) {
            final fName = filterMatch.group(1);
            String? fArg = filterMatch.group(2)?.trim();

            // Argument ထဲက Quote တွေကို ဖြုတ်မယ်
            if (fArg != null &&
                ((fArg.startsWith("'") && fArg.endsWith("'")) ||
                    (fArg.startsWith('"') && fArg.endsWith('"')))) {
              fArg = fArg.substring(1, fArg.length - 1);
            }

            // Filter ရှိရင် result ကို ထပ်ဆင့် (Transform) လုပ်မယ်
            if (fName != null && filters.containsKey(fName)) {
              result = filters[fName]!(result, fArg);
            }
          }
        }
      }

      // print('opener: $opener');
      // ၂။ Security: {{{ }}} မဟုတ်ရင် Escape လုပ်မယ်
      if (opener == '{{') {
        result = _escapeHtml(result);
      }
      // print(result);

      return result;
    });
  }

  dynamic _getValues(String key, Map<String, dynamic> data) {
    key = key.trim();
    // print('val: $key');

    // ၁။ Literal String စစ်ဆေးခြင်း (Single quote သို့မဟုတ် Double quote ပါရင်)
    if ((key.startsWith("'") && key.endsWith("'")) ||
        (key.startsWith('"') && key.endsWith('"'))) {
      // Quote တွေကို ဖြုတ်ပြီး စာသားသက်သက်ကို ပြန်ပေးမယ်
      return key.substring(1, key.length - 1);
    }

    // key မှာ . ပါရင် loop
    if (key.contains('.')) {
      dynamic current = data;
      final parts = key.split('.');
      for (var part in parts) {
        if (current is Map) {
          current = current[part];
        } else {
          return '';
        }
      }
      return current ?? '';
    }
    return data[key] ?? '';
  }

  String _removeLineComments(String source) {
    // Pattern ရှင်းလင်းချက်:
    // ^       : Line တစ်ခုရဲ့ အစကနေ စရှာမယ်
    // \s*     : Space အလွတ်တွေ (ရှိခဲ့ရင်) ဖမ်းမယ်
    // \/\/    : // စာသားကို ရှာမယ်
    // .*      : အနောက်က ကျန်သမျှ စာသားအကုန်လုံးကို ဖမ်းမယ်
    // $       : Line ရဲ့ အဆုံးအထိ
    final lineCommentRegex = RegExp(r'^\s*\/\/.*$', multiLine: true);

    // ဖမ်းမိတဲ့ line တစ်ခုလုံးကို string အလွတ်နဲ့ အစားထိုးမယ်
    // ပြန်လာတဲ့ result မှာ line အလွတ်တွေ ကျန်ခဲ့မှာဖြစ်လို့ .trim() လုပ်ပေးရင် ပိုသန့်သွားမယ်
    return source.replaceAll(lineCommentRegex, '').trim();
  }

  String _renderIfBlock(String source, Map<String, dynamic> data) {
    final reg = RegExp(
      r'\{\{\s*#if\s+([a-zA-Z0-9._]+)\s*\}\}([\s\S]*?)(?:\{\{\s*else\s*\}\}([\s\S]*?))?\{\{\s*/if\s*\}\}',
      multiLine: true,
      dotAll: true,
    );
    return source.replaceAllMapped(reg, (match) {
      // print(match.group(0));
      final conditionKey = match.group(1)!;
      final ifContentTemplate = match.group(2) ?? '';
      final elseContentTemplate = match.group(3) ?? '';
      // print(conditionKey);
      // print('if: $ifContentTemplate');
      // print('else: $elseContentTemplate');
      final conditionValue = _getValues(conditionKey, data);

      bool isTrue = false;
      if (conditionValue is bool) {
        isTrue = conditionValue;
      } else if (conditionValue is List) {
        isTrue = conditionValue.isNotEmpty;
      } else if (conditionValue is String) {
        isTrue = conditionValue.isNotEmpty;
      }
      // print('conditionValue: $conditionValue');

      if (isTrue) {
        return render(ifContentTemplate, data);
      } else {
        return render(elseContentTemplate, data);
      }
    });
  }

  String _renderPartials(String source) {
    // {{ include 'navbar' }} သို့မဟုတ် {{ include "footer" }} ကို ရှာမယ်

    final includeRegex = RegExp(
      r"""\{\{\s*include\s+['"]([a-zA-Z0-9].*?)['"]\s*\}\}""",
    );

    return source.replaceAllMapped(includeRegex, (match) {
      final name = match.group(1);
      return partials[name] ?? "<!-- Partial '$name' not found -->";
    });
  }

  String _escapeHtml(String html) {
    return html
        .replaceAll('&', '&amp;') // & ကို အရင်ဆုံးပြောင်းရမယ်
        .replaceAll('<', '&lt;') // < ကို စာသားအဖြစ် ပြောင်းမယ်
        .replaceAll('>', '&gt;') // > ကို စာသားအဖြစ် ပြောင်းမယ်
        .replaceAll('"', '&quot;') // " ကို ပြောင်းမယ်
        .replaceAll("'", '&#39;'); // ' ကို ပြောင်းမယ်
  }
}
