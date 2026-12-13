import 'package:flutter/material.dart';

const _kPillHeight = 50.0;

class _SheetTone {
  final bool dark;
  const _SheetTone(this.dark);

  static _SheetTone of(BuildContext context) {
    return _SheetTone(Theme.of(context).brightness == Brightness.dark);
  }

  Color get label => dark ? Colors.white : const Color(0xFF1C1C1E);
  Color get hint =>
      dark ? Colors.white.withOpacity(0.38) : const Color(0xFF8E8E93);
  Color get line =>
      dark ? Colors.white.withOpacity(0.16) : const Color(0xFFD1D1D6);
  Color get field => dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
  Color get fieldText => dark ? Colors.white : const Color(0xFF1C1C1E);
  Color get filled => dark ? const Color(0xFF3A3A3C) : const Color(0xFFF2F2F7);
  Color get hairline =>
      dark ? Colors.white.withOpacity(0.16) : const Color(0xFFD1D1D6);
  Color get onFilled => dark ? Colors.white : const Color(0xFF1C1C1E);
}

class SignInPill extends StatelessWidget {
  final Widget leading;
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool busy;

  const SignInPill({
    Key? key,
    required this.leading,
    required this.label,
    required this.onPressed,
    this.filled = true,
    this.busy = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tone = _SheetTone.of(context);
    final enabled = onPressed != null && !busy;
    final background = filled ? tone.filled : Colors.transparent;
    final foreground = filled ? tone.onFilled : tone.label;
    return SizedBox(
      height: _kPillHeight,
      width: double.infinity,
      child: Material(
        color: (enabled || busy) ? background : tone.field,
        shape: StadiumBorder(side: BorderSide(color: tone.hairline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          hoverColor: tone.label.withOpacity(0.06),
          splashColor: tone.label.withOpacity(0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                SizedBox(width: 22, height: 22, child: Center(child: leading)),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.41,
                      color: foreground,
                      height: 1.05,
                    ),
                  ),
                ),
                SizedBox(
                  width: 22,
                  height: 22,
                  child: busy
                      ? Padding(
                          padding: const EdgeInsets.all(2),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: foreground.withOpacity(0.7),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SignInOrRule extends StatelessWidget {
  final String label;

  const SignInOrRule({Key? key, required this.label}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tone = _SheetTone.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: tone.line)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: tone.hint,
              ),
            ),
          ),
          Expanded(child: Container(height: 1, color: tone.line)),
        ],
      ),
    );
  }
}

class SignInField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final bool secret;
  final String? errorText;

  const SignInField({
    Key? key,
    required this.controller,
    required this.hint,
    this.focusNode,
    this.secret = false,
    this.errorText,
  }) : super(key: key);

  @override
  State<SignInField> createState() => _SignInFieldState();
}

class _SignInFieldState extends State<SignInField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final tone = _SheetTone.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: tone.hairline),
    );
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: widget.secret && _hidden,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: tone.fieldText,
      ),
      cursorColor: tone.fieldText,
      textInputAction:
          widget.secret ? TextInputAction.done : TextInputAction.next,
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        hintStyle: TextStyle(
          color: tone.hint,
          fontWeight: FontWeight.w400,
        ),
        filled: true,
        fillColor: tone.field,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tone.label.withOpacity(0.45)),
        ),
        errorText: widget.errorText,
        errorMaxLines: 3,
        errorStyle: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 12,
          height: 1.25,
        ),
        suffixIconConstraints:
            const BoxConstraints.tightFor(width: 44, height: 44),
        suffixIcon: widget.secret
            ? IconButton(
                tooltip: _hidden ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _hidden = !_hidden),
                splashRadius: 18,
                padding: EdgeInsets.zero,
                icon: Icon(
                  _hidden
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: tone.hint,
                ),
              )
            : null,
      ),
    );
  }
}
