import SwiftUI
import UIKit

struct InlineSpeechTag: Equatable {
    let label: String
    let tag: String

    static let gemini38Tags: [InlineSpeechTag] = [
        InlineSpeechTag(label: "短停顿", tag: "<short pause>"),
        InlineSpeechTag(label: "长停顿", tag: "<long pause>"),
        InlineSpeechTag(label: "轻笑", tag: "<laugh>"),
        InlineSpeechTag(label: "叹气", tag: "<sigh>"),
        InlineSpeechTag(label: "换气", tag: "<breath>"),
    ]
}

/// 持有对原生 UITextView 的弱引用与上次光标位置，支持精准光标处插入内联标记
@MainActor
final class LongTextEditorController: ObservableObject {
    weak var textView: UITextView?
    var lastSelectedRange: NSRange = NSRange(location: 0, length: 0)

    func dismissKeyboard() {
        textView?.resignFirstResponder()
    }

    func focus() {
        textView?.becomeFirstResponder()
    }

    /// 在当前光标位置（或选中区域）精准插入标记；若未聚焦则插入上次记忆的光标位置或末尾
    func insertTag(_ tag: String, fallbackText: Binding<String>) {
        replaceSelection(fallbackText: fallbackText) { text, range in
            Self.formattedTagForInsertion(tag, in: text, at: range)
        }
    }

    func insertText(_ text: String, fallbackText: Binding<String>) {
        replaceSelection(fallbackText: fallbackText) { _, _ in text }
    }

    private func replaceSelection(fallbackText: Binding<String>, replacement: (NSString, NSRange) -> String) {
        if let textView {
            // 若中文输入法正处于拼音组合态，先确认现有组合文本，避免吞字
            if textView.markedTextRange != nil {
                textView.unmarkText()
            }

            let currentNSString = (textView.text ?? "") as NSString
            let rawRange = textView.isFirstResponder ? textView.selectedRange : lastSelectedRange
            let clampedLocation = min(max(0, rawRange.location), currentNSString.length)
            let clampedLength = min(max(0, rawRange.length), currentNSString.length - clampedLocation)
            let safeRange = NSRange(location: clampedLocation, length: clampedLength)

            let formatted = replacement(currentNSString, safeRange)

            if let startPos = textView.position(from: textView.beginningOfDocument, offset: safeRange.location),
               let endPos = textView.position(from: startPos, offset: safeRange.length),
               let textRange = textView.textRange(from: startPos, to: endPos) {
                textView.replace(textRange, withText: formatted)
            } else {
                let updated = currentNSString.replacingCharacters(in: safeRange, with: formatted)
                textView.text = updated
                let newCursor = safeRange.location + (formatted as NSString).length
                textView.selectedRange = NSRange(location: newCursor, length: 0)
            }

            lastSelectedRange = textView.selectedRange
            fallbackText.wrappedValue = textView.text ?? ""
            textView.scrollRangeToVisible(textView.selectedRange)
            return
        }

        // Fallback（极少出现：尚未挂载 UITextView）
        let original = fallbackText.wrappedValue as NSString
        let location = min(lastSelectedRange.location, original.length)
        let range = NSRange(location: location, length: min(lastSelectedRange.length, original.length - location))
        let inserted = replacement(original, range)
        fallbackText.wrappedValue = original.replacingCharacters(in: range, with: inserted)
        lastSelectedRange = NSRange(location: location + inserted.utf16.count, length: 0)
    }

    static func formattedTagForInsertion(_ tag: String, in text: NSString, at range: NSRange) -> String {
        let needsLeadingSpace: Bool = {
            guard range.location > 0 else { return false }
            let prevChar = text.substring(with: NSRange(location: range.location - 1, length: 1))
            return prevChar != " " && prevChar != "\n" && prevChar != "\t"
        }()

        let needsTrailingSpace: Bool = {
            let afterPos = range.location + range.length
            guard afterPos < text.length else { return true }
            let nextChar = text.substring(with: NSRange(location: afterPos, length: 1))
            return nextChar != " " && nextChar != "\t"
        }()

        var output = tag
        if needsLeadingSpace { output = " " + output }
        if needsTrailingSpace { output += " " }
        return output
    }

    /// 纯函数版本，便于单元测试验证光标位置插入逻辑
    static func insertingInlineTag(_ tag: String, into text: String, at range: NSRange) -> (text: String, cursorLocation: Int) {
        let nsText = text as NSString
        let loc = min(max(0, range.location), nsText.length)
        let len = min(max(0, range.length), nsText.length - loc)
        let safeRange = NSRange(location: loc, length: len)
        let formatted = formattedTagForInsertion(tag, in: nsText, at: safeRange)
        let newText = nsText.replacingCharacters(in: safeRange, with: formatted)
        let newCursor = safeRange.location + (formatted as NSString).length
        return (newText, newCursor)
    }
}

/// 高性能原生 UITextView 长文本编辑器：
/// 1. 彻底规避 SwiftUI TextEditor 在 ScrollView 中因中文 IME 拼音组合引发的光标跳飞与底部大空白
/// 2. 在键盘正上方挂载原生自适应工具栏：左等宽字数 + 中间横向平滑可滚动内联标记胶囊 + 右「完成」
/// 3. 支持在当前光标位置精准插入内联标记并保留 Undo 栈
struct LongTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    let showInlineTags: Bool
    let inlineTags: [InlineSpeechTag]
    let appearanceMode: AppAppearanceMode
    let appTheme: AppTheme
    let controller: LongTextEditorController

    private var uiInterfaceStyle: UIUserInterfaceStyle {
        switch appearanceMode {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.isScrollEnabled = true
        textView.alwaysBounceVertical = true
        textView.showsVerticalScrollIndicator = true
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 4, bottom: 14, right: 4)
        textView.textContainer.lineFragmentPadding = 4
        textView.adjustsFontForContentSizeCategory = true
        textView.accessibilityLabel = "朗读文本"
        // 禁用非连续布局，彻底消除长文本中间编辑/中文输入时光标与内容跳到底部并出现空白的 UIKit 经典问题
        textView.layoutManager.allowsNonContiguousLayout = false

        let palette = appTheme.palette
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 6
        let typingAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.preferredFont(forTextStyle: .body),
            .foregroundColor: UIColor(palette.textPrimary),
            .paragraphStyle: paragraphStyle,
        ]
        textView.typingAttributes = typingAttrs
        textView.font = UIFont.preferredFont(forTextStyle: .body)
        textView.textColor = UIColor(palette.textPrimary)
        textView.tintColor = UIColor(palette.accent)

        // 占位提示 Label
        let placeholderLabel = UILabel()
        placeholderLabel.text = placeholder
        placeholderLabel.font = UIFont.preferredFont(forTextStyle: .body)
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.isAccessibilityElement = false
        placeholderLabel.textColor = UIColor(palette.textTertiary)
        placeholderLabel.numberOfLines = 0
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        textView.addSubview(placeholderLabel)
        NSLayoutConstraint.activate([
            placeholderLabel.topAnchor.constraint(equalTo: textView.topAnchor, constant: 10),
            placeholderLabel.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 8),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: textView.frameLayoutGuide.trailingAnchor, constant: -10),
        ])
        context.coordinator.placeholderLabel = placeholderLabel

        // 键盘上方原生工具栏（左字数 + 中间横向可滚标记胶囊 + 右完成）
        let accessory = KeyboardTagAccessoryView(
            tags: inlineTags,
            onInsertTag: { [weak coordinator = context.coordinator] tag in
                coordinator?.handleInsertTag(tag)
            },
            onDone: { [weak textView] in
                textView?.resignFirstResponder()
            }
        )
        accessory.setTagsVisible(showInlineTags)
        accessory.applyTheme(appTheme)
        accessory.updateCharCount(text.trimmingCharacters(in: .whitespacesAndNewlines).count)
        accessory.overrideUserInterfaceStyle = uiInterfaceStyle
        textView.overrideUserInterfaceStyle = uiInterfaceStyle
        textView.inputAccessoryView = accessory
        context.coordinator.accessoryView = accessory

        textView.text = text
        placeholderLabel.isHidden = !text.isEmpty
        controller.textView = textView

        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        controller.textView = textView

        // 颜色与外观模式适配（切换明亮/暗色模式或视觉主题时同步正文和键盘工具栏）
        let palette = appTheme.palette
        textView.overrideUserInterfaceStyle = uiInterfaceStyle
        textView.tintColor = UIColor(palette.accent)
        context.coordinator.accessoryView?.overrideUserInterfaceStyle = uiInterfaceStyle
        context.coordinator.accessoryView?.applyTheme(appTheme)
        textView.textColor = UIColor(palette.textPrimary)
        var attrs = textView.typingAttributes
        attrs[.foregroundColor] = UIColor(palette.textPrimary)
        textView.typingAttributes = attrs
        context.coordinator.placeholderLabel?.textColor = UIColor(palette.textTertiary)

        // 工具栏状态更新（模型切换时显隐标记胶囊）
        context.coordinator.accessoryView?.setTagsVisible(showInlineTags)

        // 关键：当中文输入法处于拼音组合态（markedTextRange != nil）时，绝不覆写 textView.text，防止打断选词与光标跳飞
        if textView.markedTextRange == nil && !context.coordinator.isSyncingFromTextView {
            if textView.text != text {
                let previousOffset = textView.contentOffset
                let paragraphStyle = NSMutableParagraphStyle()
                paragraphStyle.lineSpacing = 6
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.preferredFont(forTextStyle: .body),
                    .foregroundColor: UIColor(palette.textPrimary),
                    .paragraphStyle: paragraphStyle,
                ]
                textView.attributedText = NSAttributedString(string: text, attributes: attrs)
                textView.typingAttributes = attrs
                let newLength = (text as NSString).length
                let clampedLoc = min(controller.lastSelectedRange.location, newLength)
                textView.selectedRange = NSRange(location: clampedLoc, length: 0)
                controller.lastSelectedRange = textView.selectedRange
                if text.isEmpty {
                    textView.setContentOffset(.zero, animated: false)
                } else {
                    textView.setContentOffset(previousOffset, animated: false)
                }
            }
        }

        let currentText = textView.text ?? ""
        context.coordinator.placeholderLabel?.isHidden = !currentText.isEmpty
        context.coordinator.accessoryView?.updateCharCount(
            currentText.trimmingCharacters(in: .whitespacesAndNewlines).count
        )

        // 外部要求收起键盘时同步
        if !isFocused && textView.isFirstResponder {
            textView.resignFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: LongTextEditor
        weak var placeholderLabel: UILabel?
        weak var accessoryView: KeyboardTagAccessoryView?
        var isSyncingFromTextView = false

        init(parent: LongTextEditor) {
            self.parent = parent
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.controller.lastSelectedRange = textView.selectedRange
            if !parent.isFocused {
                DispatchQueue.main.async {
                    self.parent.isFocused = true
                }
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.controller.lastSelectedRange = textView.selectedRange
            // 结束编辑时确保未提交文本也同步到绑定
            let latest = textView.text ?? ""
            if parent.text != latest {
                isSyncingFromTextView = true
                parent.text = latest
                isSyncingFromTextView = false
            }
            if parent.isFocused {
                DispatchQueue.main.async {
                    self.parent.isFocused = false
                }
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            if textView.markedTextRange == nil {
                parent.controller.lastSelectedRange = textView.selectedRange
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            let rawText = textView.text ?? ""
            placeholderLabel?.isHidden = !rawText.isEmpty
            accessoryView?.updateCharCount(
                rawText.trimmingCharacters(in: .whitespacesAndNewlines).count
            )

            // 中文输入法拼音组合阶段不触发 SwiftUI 反向重刷，杜绝页面跳动和底部空白
            guard textView.markedTextRange == nil else { return }

            parent.controller.lastSelectedRange = textView.selectedRange
            if parent.text != rawText {
                isSyncingFromTextView = true
                parent.text = rawText
                isSyncingFromTextView = false
            }
        }

        @MainActor
        func handleInsertTag(_ tag: String) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            parent.controller.insertTag(tag, fallbackText: parent.$text)
            if let textView = parent.controller.textView {
                let updated = textView.text ?? ""
                placeholderLabel?.isHidden = !updated.isEmpty
                accessoryView?.updateCharCount(
                    updated.trimmingCharacters(in: .whitespacesAndNewlines).count
                )
            }
        }
    }
}

/// 键盘顶部自适应工具栏（高度 48pt）：
/// 左：等宽字数统计 | 中：横向平滑可滚动的内联标记胶囊（永不折行/不挤爆） | 右：强调色「完成」按钮
final class KeyboardTagAccessoryView: UIInputView {
    private let solidBackgroundView = UIView()
    private let countLabel = UILabel()
    private let tagsScrollView = UIScrollView()
    private let tagsStackView = UIStackView()
    private let doneButton = UIButton(type: .system)
    private let topDivider = UIView()
    private let bottomDivider = UIView()
    private let fadeMaskLayer = CAGradientLayer()
    private let tagsContainer = UIView()

    private let onInsertTag: (String) -> Void
    private let onDone: () -> Void
    private var tagButtons: [UIButton] = []

    init(
        tags: [InlineSpeechTag],
        onInsertTag: @escaping (String) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.onInsertTag = onInsertTag
        self.onDone = onDone
        // 使用 .default + 显式不透明底层视图，避免 iOS 26/27 下 .keyboard 样式过透导致与正文重影
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 48), inputViewStyle: .default)
        autoresizingMask = .flexibleWidth
        self.allowsSelfSizing = true
        self.isOpaque = true
        self.backgroundColor = UIColor(DS.ColorToken.surface)
        setupUI(tags: tags)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 48)
    }

    private func setupUI(tags: [InlineSpeechTag]) {
        // 铺满全宽高的纯色不透明背景层，彻底遮蔽后方滚动正文
        solidBackgroundView.backgroundColor = UIColor(DS.ColorToken.surface)
        solidBackgroundView.isOpaque = true
        solidBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(solidBackgroundView)

        // 顶部与底部 0.5pt 精细分割线
        topDivider.backgroundColor = UIColor(DS.ColorToken.hairline)
        topDivider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topDivider)

        bottomDivider.backgroundColor = UIColor(DS.ColorToken.hairline)
        bottomDivider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomDivider)

        // 左侧等宽字数统计
        countLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        countLabel.textColor = UIColor(DS.ColorToken.textSecondary)
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(countLabel)

        // 右侧「完成」按钮（最小 44pt 触控热区）
        var doneConfig = UIButton.Configuration.filled()
        doneConfig.title = "完成"
        doneConfig.baseBackgroundColor = UIColor(DS.ColorToken.accentFill)
        doneConfig.baseForegroundColor = .white
        doneConfig.cornerStyle = .medium
        doneConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        doneConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            return outgoing
        }
        doneButton.configuration = doneConfig
        doneButton.addAction(UIAction { [weak self] _ in self?.onDone() }, for: .touchUpInside)
        doneButton.setContentHuggingPriority(.required, for: .horizontal)
        doneButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(doneButton)

        // 中间横向可滚动标记区（左右端轻微渐变暗示可横滑）
        tagsContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tagsContainer)

        tagsScrollView.showsHorizontalScrollIndicator = false
        tagsScrollView.showsVerticalScrollIndicator = false
        tagsScrollView.alwaysBounceHorizontal = true
        tagsScrollView.contentInset = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 10)
        tagsScrollView.translatesAutoresizingMaskIntoConstraints = false
        tagsContainer.addSubview(tagsScrollView)

        tagsStackView.axis = .horizontal
        tagsStackView.alignment = .center
        tagsStackView.spacing = 6
        tagsStackView.translatesAutoresizingMaskIntoConstraints = false
        tagsScrollView.addSubview(tagsStackView)

        for item in tags {
            let btn = makeTagButton(item: item)
            tagButtons.append(btn)
            tagsStackView.addArrangedSubview(btn)
        }

        // 左右微弱淡出遮罩，提示还有更多标签可横滑
        fadeMaskLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor,
        ]
        fadeMaskLayer.locations = [0.0, 0.03, 0.94, 1.0]
        fadeMaskLayer.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMaskLayer.endPoint = CGPoint(x: 1, y: 0.5)
        tagsContainer.layer.mask = fadeMaskLayer

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 48),

            solidBackgroundView.topAnchor.constraint(equalTo: topAnchor),
            solidBackgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
            solidBackgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            solidBackgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),

            topDivider.topAnchor.constraint(equalTo: topAnchor),
            topDivider.leadingAnchor.constraint(equalTo: leadingAnchor),
            topDivider.trailingAnchor.constraint(equalTo: trailingAnchor),
            topDivider.heightAnchor.constraint(equalToConstant: 0.5),

            bottomDivider.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomDivider.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomDivider.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomDivider.heightAnchor.constraint(equalToConstant: 0.5),

            countLabel.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            doneButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -10),
            doneButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            doneButton.heightAnchor.constraint(equalToConstant: 44),

            tagsContainer.leadingAnchor.constraint(equalTo: countLabel.trailingAnchor, constant: 8),
            tagsContainer.trailingAnchor.constraint(equalTo: doneButton.leadingAnchor, constant: -8),
            tagsContainer.topAnchor.constraint(equalTo: topDivider.bottomAnchor),
            tagsContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            tagsScrollView.topAnchor.constraint(equalTo: tagsContainer.topAnchor),
            tagsScrollView.bottomAnchor.constraint(equalTo: tagsContainer.bottomAnchor),
            tagsScrollView.leadingAnchor.constraint(equalTo: tagsContainer.leadingAnchor),
            tagsScrollView.trailingAnchor.constraint(equalTo: tagsContainer.trailingAnchor),

            tagsStackView.topAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.topAnchor),
            tagsStackView.bottomAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.bottomAnchor),
            tagsStackView.leadingAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.leadingAnchor),
            tagsStackView.trailingAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.trailingAnchor),
            tagsStackView.heightAnchor.constraint(equalTo: tagsScrollView.frameLayoutGuide.heightAnchor),
        ])
    }

    private func makeTagButton(item: InlineSpeechTag) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = item.label
        config.baseBackgroundColor = UIColor(DS.ColorToken.surfaceSecondary)
        config.baseForegroundColor = UIColor(DS.ColorToken.textPrimary)
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
        config.background.strokeColor = UIColor(DS.ColorToken.hairline)
        config.background.strokeWidth = 0.5
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 12, weight: .medium)
            return outgoing
        }
        let button = UIButton(configuration: config)
        button.addAction(UIAction { [weak self] _ in
            self?.onInsertTag(item.tag)
        }, for: .touchUpInside)
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fadeMaskLayer.frame = tagsContainer.bounds
    }

    func updateCharCount(_ count: Int) {
        countLabel.text = "\(count) 字"
    }

    func setTagsVisible(_ visible: Bool) {
        tagsContainer.isHidden = !visible
    }

    func applyTheme(_ theme: AppTheme) {
        let palette = theme.palette
        let surfaceColor = UIColor(palette.surface)
        let secondaryColor = UIColor(palette.surfaceSecondary)
        let hairlineColor = UIColor(palette.hairline)
        let primaryText = UIColor(palette.textPrimary)
        let secondaryText = UIColor(palette.textSecondary)
        let doneFill = UIColor(theme.usesWarmPaperStyle ? palette.brandFill : palette.accentFill)

        backgroundColor = surfaceColor
        solidBackgroundView.backgroundColor = surfaceColor
        topDivider.backgroundColor = hairlineColor
        bottomDivider.backgroundColor = hairlineColor
        countLabel.textColor = secondaryText

        if var doneConfig = doneButton.configuration {
            doneConfig.baseBackgroundColor = doneFill
            doneConfig.baseForegroundColor = UIColor(theme.usesWarmPaperStyle ? palette.brandForeground : .white)
            doneButton.configuration = doneConfig
        }

        for button in tagButtons {
            if var config = button.configuration {
                config.baseBackgroundColor = secondaryColor
                config.baseForegroundColor = primaryText
                config.background.strokeColor = hairlineColor
                button.configuration = config
            }
        }
    }
}
