import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/theme.dart';

/// Secure Lock Screen protecting the Financial Vault.
/// Reuses the aesthetic of the landing splash screen with the cozy lofi wallpaper,
/// cinematic gradient, and requires PIN "2026" to grant access.
class VaultSecuritySplash extends StatefulWidget {
  final VoidCallback onUnlocked;

  const VaultSecuritySplash({super.key, required this.onUnlocked});

  @override
  State<VaultSecuritySplash> createState() => _VaultSecuritySplashState();
}

class _VaultSecuritySplashState extends State<VaultSecuritySplash>
    with SingleTickerProviderStateMixin {
  static const String _correctPin = '2026';
  String _enteredPin = '';
  bool _hasError = false;
  String _errorMessage = 'Enter 4-digit PIN to access sensitive financial records';
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _shakeAnimation = Tween<double>(begin: 0.0, end: 12.0)
        .chain(CurveTween(curve: Curves.elasticIn))
        .animate(_shakeController);

    // Request keyboard focus for desktop typing
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _shakeController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onDigitPressed(String digit) {
    if (_enteredPin.length < 4) {
      setState(() {
        _hasError = false;
        _errorMessage = 'Enter 4-digit PIN to access sensitive financial records';
        _enteredPin += digit;
      });

      if (_enteredPin.length == 4) {
        _validatePin();
      }
    }
  }

  void _onBackspacePressed() {
    if (_enteredPin.isNotEmpty) {
      setState(() {
        _hasError = false;
        _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      });
    }
  }

  void _validatePin() {
    if (_enteredPin == _correctPin) {
      // Success! Play feedback and unlock
      HapticFeedback.mediumImpact();
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted) {
          widget.onUnlocked();
        }
      });
    } else {
      // Failed PIN
      HapticFeedback.heavyImpact();
      _shakeController.forward(from: 0.0);
      setState(() {
        _hasError = true;
        _errorMessage = 'Incorrect PIN. Please enter 2026 to unlock.';
        _enteredPin = '';
      });
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final keyLabel = event.logicalKey.keyLabel;
      if (RegExp(r'^[0-9]$').hasMatch(keyLabel)) {
        _onDigitPressed(keyLabel);
        return KeyEventResult.handled;
      } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
        _onBackspacePressed();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Cozy green lofi aesthetic wallpaper matching landing splash
            Image.asset(
              'assets/images/splash_lofi_wallpaper.jpeg',
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (context, error, stackTrace) {
                return Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF0F2F26),
                        Color(0xFF0A201A),
                        Color(0xFF061410),
                      ],
                    ),
                  ),
                );
              },
            ),

            // 2. Cinematic dark overlay for contrast & focus
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.65),
                    Colors.black.withValues(alpha: 0.50),
                    Colors.black.withValues(alpha: 0.85),
                  ],
                ),
              ),
            ),

            // 3. Central PIN Authentication Card
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: FrostedGlass(
                    borderRadius: BorderRadius.circular(28),
                    blur: 24,
                    color: Colors.black.withValues(alpha: 0.45),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                      width: 1.2,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Shield / Lock Badge with Mint Glow
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppColors.mint.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.mint.withValues(alpha: 0.45),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.mint.withValues(alpha: 0.3),
                                blurRadius: 20,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.shield_outlined,
                            size: 32,
                            color: AppColors.mint,
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Title
                        const Text(
                          'M.P.A.S VAULT',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2.0,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),

                        // Error or hint description
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontSize: 12,
                            color: _hasError ? const Color(0xFFF87171) : Colors.white70,
                            fontWeight: _hasError ? FontWeight.w600 : FontWeight.normal,
                          ),
                          textAlign: TextAlign.center,
                          child: Text(_errorMessage),
                        ),

                        const SizedBox(height: 24),

                        // PIN Bullets with Shake Animation
                        AnimatedBuilder(
                          animation: _shakeController,
                          builder: (context, child) {
                            final offset = mathSinOffset(_shakeAnimation.value);
                            return Transform.translate(
                              offset: Offset(offset, 0),
                              child: child,
                            );
                          },
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(4, (index) {
                              final isFilled = index < _enteredPin.length;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                margin: const EdgeInsets.symmetric(horizontal: 10),
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isFilled
                                      ? (_hasError ? const Color(0xFFEF4444) : AppColors.mint)
                                      : Colors.white.withValues(alpha: 0.15),
                                  border: Border.all(
                                    color: isFilled
                                        ? (_hasError ? const Color(0xFFEF4444) : AppColors.mint)
                                        : Colors.white38,
                                    width: 1.5,
                                  ),
                                  boxShadow: isFilled
                                      ? [
                                          BoxShadow(
                                            color: (_hasError
                                                    ? const Color(0xFFEF4444)
                                                    : AppColors.mint)
                                                .withValues(alpha: 0.5),
                                            blurRadius: 10,
                                            spreadRadius: 1,
                                          ),
                                        ]
                                      : null,
                                ),
                              );
                            }),
                          ),
                        ),

                        const SizedBox(height: 28),

                        // Numeric Keypad
                        _buildKeypad(),

                        const SizedBox(height: 12),

                        // Quick Hint for First-time/Demo
                        const Text(
                          'Enter Security PIN',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white30,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: ['1', '2', '3'].map((d) => _buildKeypadButton(d)).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: ['4', '5', '6'].map((d) => _buildKeypadButton(d)).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: ['7', '8', '9'].map((d) => _buildKeypadButton(d)).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            // Clear all
            _buildActionKey(
              icon: Icons.clear_rounded,
              tooltip: 'Clear',
              onTap: () {
                setState(() {
                  _enteredPin = '';
                  _hasError = false;
                });
              },
            ),
            // '0'
            _buildKeypadButton('0'),
            // Backspace
            _buildActionKey(
              icon: Icons.backspace_outlined,
              tooltip: 'Backspace',
              onTap: _onBackspacePressed,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeypadButton(String digit) {
    return InkWell(
      onTap: () => _onDigitPressed(digit),
      borderRadius: BorderRadius.circular(32),
      splashColor: AppColors.mint.withValues(alpha: 0.3),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.18),
            width: 1,
          ),
        ),
        child: Center(
          child: Text(
            digit,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionKey({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(32),
      splashColor: Colors.white24,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(icon, size: 22, color: Colors.white70),
        ),
      ),
    );
  }

  double mathSinOffset(double val) {
    // Generate a quick shake oscillation
    return val == 0.0 ? 0.0 : (val % 2 == 0 ? val : -val);
  }
}
