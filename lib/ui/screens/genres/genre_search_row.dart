import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movies/ui/theme/theme.dart';

typedef OnSearch = void Function(String searchString);

class GenreSearchRow extends ConsumerStatefulWidget {
  final String searchText;
  final OnSearch onSearch;
  const GenreSearchRow(this.searchText, this.onSearch, {super.key});
  @override
  ConsumerState<GenreSearchRow> createState() => _GenreSearchRowState();
}

class _GenreSearchRowState extends ConsumerState<GenreSearchRow> {
  late TextEditingController animeTextController = TextEditingController(
    text: widget.searchText,
  );
  late FocusNode textFocusNode = FocusNode();

  @override
  void dispose() {
    animeTextController.dispose();
    textFocusNode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant GenreSearchRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 仅在外部搜索词变化时同步，避免输入过程中（中文 IME 组合态）被 build 重置
    if (widget.searchText != oldWidget.searchText &&
        widget.searchText != animeTextController.text) {
      animeTextController.value = TextEditingValue(
        text: widget.searchText,
        selection: TextSelection.collapsed(offset: widget.searchText.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = ArchiveTone.of(context);
    return TextField(
      style: TextStyle(color: tone.ink),
      focusNode: textFocusNode,
      // 注意：不要设置 autocorrect:false / enableSuggestions:false /
      // enableIMEPersonalizedLearning:false。它们在 Android 上会带上
      // NO_SUGGESTIONS / NO_PERSONALIZED_LEARNING 标记，vivo 等系统输入法
      // 会因此把输入框当成密码/敏感场景，强制切到「安全键盘」并禁用中文输入。
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.search,
      autofocus: false,
      onSubmitted: widget.onSearch,
      controller: animeTextController,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        filled: true,
        focusColor: tone.surface,
        focusedBorder: null,
        enabledBorder: null,
        fillColor: tone.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
        hintText: 'anime name, genre',
        hintStyle: body1Regular.copyWith(color: tone.muted, fontSize: 13),
        suffixIcon: IconButton(
          onPressed: () {
            animeTextController.clear();
          },
          icon: Icon(Icons.close, size: 18, color: tone.ink),
        ),
        prefixIcon: IconButton(
          icon: Icon(Icons.search, size: 20, color: tone.ink),
          onPressed: () {
            widget.onSearch(animeTextController.text);
          },
        ),
      ),
    );
  }
}
