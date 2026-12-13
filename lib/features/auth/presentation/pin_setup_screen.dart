import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'pin_controls.dart';

class PinSetupScreen extends StatefulWidget {
  const PinSetupScreen({super.key, required this.onSetup});
  final Future<void> Function(String) onSetup;
  @override
  State<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends State<PinSetupScreen> {
  String digits = '', first = '';
  int length = 4;
  bool confirming = false, busy = false;
  String? error;
  void addDigit(String value) {
    if (busy || digits.length == length) return;
    setState(() {
      digits += value;
      error = null;
    });
    if (digits.length != length) return;
    if (!confirming) {
      setState(() {
        first = digits;
        digits = '';
        confirming = true;
      });
    } else if (digits != first) {
      setState(() {
        digits = '';
        first = '';
        confirming = false;
        error = 'PINs did not match. Try again.';
      });
    } else {
      save();
    }
  }

  void backspace() {
    if (!busy && digits.isNotEmpty) {
      setState(() => digits = digits.substring(0, digits.length - 1));
    }
  }

  void clear() {
    if (!busy) setState(() => digits = '');
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await widget.onSetup(digits);
    } catch (failure) {
      debugPrint('PIN setup failed: $failure');
      if (mounted) {
        setState(() {
          digits = '';
          first = '';
          confirming = false;
          error = failure is TimeoutException
              ? 'Saving took too long. Please try again.'
              : 'Could not save PIN. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = PinPalette(context);
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 650;
            final keySize = math.min(
              72.0,
              math.max(44.0, (constraints.maxHeight - 340) / 4.5),
            );
            return SingleChildScrollView(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(height: compact ? 8 : 30),
                        PinBrand(palette: palette, size: compact ? 58 : 78),
                        SizedBox(height: compact ? 12 : 24),
                        Text(
                          confirming ? 'Confirm your PIN' : 'Create a PIN',
                          style: TextStyle(
                            color: palette.foreground,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!confirming)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: SegmentedButton<int>(
                              segments: const [
                                ButtonSegment(
                                  value: 4,
                                  label: Text('4 digits'),
                                ),
                                ButtonSegment(
                                  value: 6,
                                  label: Text('6 digits'),
                                ),
                              ],
                              selected: {length},
                              onSelectionChanged: busy
                                  ? null
                                  : (values) => setState(() {
                                      length = values.first;
                                      digits = '';
                                      first = '';
                                      error = null;
                                    }),
                            ),
                          ),
                        SizedBox(height: compact ? 18 : 30),
                        PinDots(
                          length: length,
                          filled: digits.length,
                          palette: palette,
                        ),
                        const SizedBox(height: 17),
                        SizedBox(
                          height: 44,
                          child: Center(
                            child: Text(
                              busy ? 'Saving PIN…' : error ??
                                  (confirming
                                      ? 'Enter your PIN again'
                                      : 'Choose your PIN'),
                              style: TextStyle(
                                color: error == null
                                    ? palette.muted
                                    : palette.error,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (busy) ...[
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                        ],
                        PinKeypad(
                          palette: palette,
                          keySize: keySize,
                          enabled: !busy,
                          onDigit: addDigit,
                          onBackspace: backspace,
                          onClear: clear,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
