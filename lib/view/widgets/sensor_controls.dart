import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/locator.dart';
import '../../theme/colors.dart';

AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();

class SensorControlsWidget extends StatefulWidget {
  final bool isPlaying;
  final bool isLooping;
  final int timegapMs;
  final int numberOfReadings;
  final VoidCallback onPlayPause;
  final VoidCallback onLoop;
  final Function(int) onTimegapChanged;
  final Function(int) onNumberOfReadingsChanged;
  final VoidCallback? onClearData;
  final VoidCallback? onReset;

  const SensorControlsWidget({
    super.key,
    required this.isPlaying,
    required this.isLooping,
    required this.timegapMs,
    required this.numberOfReadings,
    required this.onPlayPause,
    required this.onLoop,
    required this.onTimegapChanged,
    required this.onNumberOfReadingsChanged,
    this.onClearData,
    this.onReset,
  });

  @override
  State<SensorControlsWidget> createState() => _SensorControlsWidgetState();
}

class _SensorControlsWidgetState extends State<SensorControlsWidget>
    with WidgetsBindingObserver {
  late TextEditingController _numberController;
  late FocusNode _textFieldFocusNode;
  bool _isKeyboardOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _numberController = TextEditingController(
      text: widget.numberOfReadings.toString(),
    );
    _textFieldFocusNode = FocusNode()..addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(SensorControlsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.numberOfReadings != oldWidget.numberOfReadings) {
      _numberController.text = widget.numberOfReadings.toString();
    }
  }

  @override
  void didChangeMetrics() {
    final isKeyboardOpen = View.of(context).viewInsets.bottom > 0;
    // On Android, Back closes the keyboard but the field keeps the focus.
    if (_isKeyboardOpen && !isKeyboardOpen) _textFieldFocusNode.unfocus();
    _isKeyboardOpen = isKeyboardOpen;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _textFieldFocusNode.removeListener(_onFocusChanged);
    _numberController.dispose();
    _textFieldFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_textFieldFocusNode.hasFocus) return;
    final number = int.tryParse(_numberController.text);
    if (number != null && number > 0) {
      widget.onNumberOfReadingsChanged(number);
    } else {
      _numberController.text = widget.numberOfReadings.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cardBackgroundColor,
        border: Border(top: BorderSide(color: primaryRed, width: 2)),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.zero,
          topRight: Radius.zero,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(26),
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _buildPlayPauseButton(),
                const SizedBox(width: 12),
                Expanded(child: _buildNumberOfReadingsField()),
                const SizedBox(width: 12),
                _buildLoopButton(),
                if (widget.onClearData != null || widget.onReset != null) ...[
                  const SizedBox(width: 12),
                  _buildActionButtons(),
                ],
              ],
            ),
            const SizedBox(height: 16),
            _buildTimegapSlider(),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayPauseButton() {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: primaryRed,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: primaryRed.withAlpha(80),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: IconButton(
        onPressed: () {
          _textFieldFocusNode.unfocus();
          widget.onPlayPause();
        },
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(CircleBorder()),
          side: WidgetStateProperty.resolveWith((states) {
            return BorderSide(
              color: states.contains(WidgetState.focused)
                  ? blackTextColor
                  : Colors.transparent,
              width: 2,
            );
          }),
        ),
        tooltip:
            widget.isPlaying ? appLocalizations.pause : appLocalizations.play,
        icon: Icon(
          widget.isPlaying ? Icons.pause : Icons.play_arrow,
          color: buttonTextColor,
          size: 24,
        ),
      ),
    );
  }

  Widget _buildNumberOfReadingsField() {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        border: Border.all(color: sensorControlsTextBox),
        borderRadius: BorderRadius.circular(8),
        color: cardBackgroundColor,
      ),
      child: TextField(
        controller: _numberController,
        focusNode: _textFieldFocusNode,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(
          fontSize: 14,
          color: blackTextColor,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.only(top: 13),
          hintText: appLocalizations.numberOfSampes,
        ),
        cursorColor: blackTextColor,
        onSubmitted: (_) => _textFieldFocusNode.unfocus(),
        onTapUpOutside: (_) => _textFieldFocusNode.unfocus(),
      ),
    );
  }

  Widget _buildLoopButton() {
    return Semantics(
      toggled: widget.isLooping,
      child: SizedBox(
        width: 48,
        height: 48,
        child: IconButton(
          onPressed: widget.onLoop,
          tooltip: appLocalizations.loopMode,
          padding: const EdgeInsets.all(6),
          icon: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: widget.isLooping
                  ? primaryRed.withAlpha(26)
                  : sensorStatusBackgroundColor,
              border: Border.all(
                color: widget.isLooping ? primaryRed : sensorStatusBorder,
                width: 1,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              Icons.all_inclusive,
              color: widget.isLooping ? primaryRed : sensorControlIconColor,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onClearData != null)
          _buildActionButton(
            icon: Icons.clear_all,
            onTap: widget.onClearData!,
            tooltip: appLocalizations.clearData,
          ),
      ],
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required VoidCallback onTap,
    required String tooltip,
  }) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        padding: const EdgeInsets.all(6),
        icon: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sensorStatusBackgroundColor,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: sensorStatusBorder),
          ),
          child: Icon(icon, color: sensorControlIconColor, size: 18),
        ),
      ),
    );
  }

  Widget _buildTimegapSlider() {
    return Row(
      children: [
        Text(
          appLocalizations.timeGap,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: blackTextColor,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: primaryRed,
              inactiveTrackColor: sensorStatusBorder,
              thumbColor: primaryRed,
              overlayColor: primaryRed.withAlpha(50),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
              trackHeight: 2,
              valueIndicatorColor: primaryRed,
              valueIndicatorTextStyle: const TextStyle(fontSize: 12),
            ),
            child: MergeSemantics(
              child: Semantics(
                label: appLocalizations.timeGap,
                value: '${widget.timegapMs} ${appLocalizations.ms}',
                increasedValue:
                    '${(widget.timegapMs + 100).clamp(200, 1000).toInt()} ${appLocalizations.ms}',
                decreasedValue:
                    '${(widget.timegapMs - 100).clamp(200, 1000).toInt()} ${appLocalizations.ms}',
                onIncrease: () => widget.onTimegapChanged(
                  (widget.timegapMs + 100).clamp(200, 1000).toInt(),
                ),
                onDecrease: () => widget.onTimegapChanged(
                  (widget.timegapMs - 100).clamp(200, 1000).toInt(),
                ),
                child: Slider(
                  value: widget.timegapMs.toDouble(),
                  min: 200,
                  max: 1000,
                  label: '${widget.timegapMs}${appLocalizations.ms}',
                  semanticFormatterCallback: (value) =>
                      '${value.toInt()} ${appLocalizations.ms}',
                  onChanged: (value) => widget.onTimegapChanged(value.toInt()),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: sensorStatusBackgroundColor,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            '${widget.timegapMs}${appLocalizations.ms}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: blackTextColor,
            ),
          ),
        ),
      ],
    );
  }
}
