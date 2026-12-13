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
  Color get filled => dark ? const Color(0xFFF5F5F7) : Colors.white;
  Color get hairline =>
      dark ? Colors.white.withOpacity(0.16) : const Color(0xFFD1D1D6);
  Color get onFilled => const Color(0xFF1C1C1E);
  Color get filledBorder =>
      dark ? const Color(0xFFE5E5EA) : const Color(0xFF747775);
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
        shape: StadiumBorder(
          side: BorderSide(color: filled ? tone.filledBorder : tone.hairline),
        ),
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
      padding: const EdgeInsets.symmetric(vertical: 14),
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

  final bool grouped;

  const SignInField({
    Key? key,
    required this.controller,
    required this.hint,
    this.focusNode,
    this.secret = false,
    this.errorText,
    this.grouped = false,
  }) : super(key: key);

  @override
  State<SignInField> createState() => _SignInFieldState();
}

class _SignInFieldState extends State<SignInField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final tone = _SheetTone.of(context);
    final border = widget.grouped
        ? InputBorder.none
        : OutlineInputBorder(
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
        filled: !widget.grouped,
        fillColor: widget.grouped ? Colors.transparent : tone.field,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: widget.grouped
            ? InputBorder.none
            : OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: tone.label.withOpacity(0.45)),
              ),
        errorText: widget.grouped ? null : widget.errorText,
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

class SignInCredentials extends StatelessWidget {
  final TextEditingController username;
  final TextEditingController password;
  final FocusNode? usernameFocus;
  final String usernameHint;
  final String passwordHint;
  final String? usernameError;
  final String? passwordError;

  const SignInCredentials({
    Key? key,
    required this.username,
    required this.password,
    required this.usernameHint,
    required this.passwordHint,
    this.usernameFocus,
    this.usernameError,
    this.passwordError,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tone = _SheetTone.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    Widget note(String text) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, left: 8, right: 8),
        child: Text(
          text,
          style: TextStyle(color: errorColor, fontSize: 12, height: 1.25),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: tone.field,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tone.hairline),
          ),
          child: Column(
            children: [
              SignInField(
                controller: username,
                focusNode: usernameFocus,
                hint: usernameHint,
                grouped: true,
              ),
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Container(height: 1, color: tone.line),
              ),
              SignInField(
                controller: password,
                hint: passwordHint,
                secret: true,
                grouped: true,
              ),
            ],
          ),
        ),
        if (usernameError != null) note(usernameError!),
        if (passwordError != null) note(passwordError!),
      ],
    );
  }
}

