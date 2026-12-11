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
/// 2. 在键盘正上方挂载 iOS 原生悬浮毛玻璃胶囊工具栏：朗读标记快捷操作 + 竖向分割线 + 收起键盘图标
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

        // 键盘上方 iOS 原生悬浮胶囊工具栏（朗读标记 + 竖向分割线 + 收起键盘图标）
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
            }
        }
    }
}

/// iOS 原生悬浮毛玻璃胶囊键盘工具栏（总高 58pt，内置 44pt 悬浮胶囊）：
/// - iOS 26+ 使用原生 Liquid Glass (`UIGlassEffect`) 与胶囊圆角配置
/// - iOS 17–18 自动回退至系统毛玻璃材质 + 高光描边 + 轻柔投影，保持一致的悬浮质感
/// - 支持内联标记模型时：居中悬浮胶囊展示 `[ 朗读标记组 | 收起键盘图标 ]`
/// - 不支持内联标记模型时：右侧紧凑悬浮胶囊仅展示 `[ 收起键盘图标 ]`
final class KeyboardTagAccessoryView: UIInputView {
    private static let barHeight: CGFloat = 56
    private static let pillHeight: CGFloat = 46
    private static let pillHorizontalInset: CGFloat = 14
    private static let pillMaxWidth: CGFloat = 440
    private static let compactPillWidth: CGFloat = 56
    private static let dismissButtonWidth: CGFloat = 50

    private let pillShadowContainer = UIView()
    private let pillEffectView: UIVisualEffectView
    private let fallbackRimLayer = CAGradientLayer()
    private let fallbackRimMask = CAShapeLayer()
    private let usesNativeLiquidGlass: Bool

    private let tagsContainer = UIView()
    private let tagsScrollView = UIScrollView()
    private let tagsStackView = UIStackView()
    private let fadeMaskLayer = CAGradientLayer()
    private let separatorView = UIView()
    private let dismissButton = UIButton(type: .system)

    private let onInsertTag: (String) -> Void
    private let onDone: () -> Void
    private var tagButtons: [UIButton] = []
    private var showsTags = true

    private var expandedPillConstraints: [NSLayoutConstraint] = []
    private var compactPillConstraints: [NSLayoutConstraint] = []
    private var expandedInnerConstraints: [NSLayoutConstraint] = []
    private var compactInnerConstraints: [NSLayoutConstraint] = []
    private var dismissTrailingConstraint: NSLayoutConstraint?

    init(
        tags: [InlineSpeechTag],
        onInsertTag: @escaping (String) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.onInsertTag = onInsertTag
        self.onDone = onDone

        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            self.pillEffectView = UIVisualEffectView(effect: glass)
            self.usesNativeLiquidGlass = true
        } else {
            self.pillEffectView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
            self.usesNativeLiquidGlass = false
        }

        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.barHeight), inputViewStyle: .default)
        autoresizingMask = .flexibleWidth
        allowsSelfSizing = true
        isOpaque = false
        backgroundColor = .clear
        clipsToBounds = false

        setupUI(tags: tags)
        updateSurfaceAppearance()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.updateSurfaceAppearance()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.barHeight)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // 透明留白区域透传事件，仅在悬浮胶囊范围内响应点击
        let pillPoint = convert(point, to: pillShadowContainer)
        guard pillShadowContainer.bounds.contains(pillPoint) else { return nil }
        return super.hitTest(point, with: event)
    }

    private func setupUI(tags: [InlineSpeechTag]) {
        pillShadowContainer.backgroundColor = .clear
        pillShadowContainer.accessibilityIdentifier = "keyboard.pill"
        pillShadowContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pillShadowContainer)

        pillEffectView.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 26.0, *) {
            pillEffectView.cornerConfiguration = .capsule()
        } else {
            pillEffectView.layer.cornerRadius = Self.pillHeight / 2
            pillEffectView.layer.cornerCurve = .continuous
            pillEffectView.clipsToBounds = true

            fallbackRimLayer.startPoint = CGPoint(x: 0.5, y: 0)
            fallbackRimLayer.endPoint = CGPoint(x: 0.5, y: 1)
            fallbackRimMask.fillColor = UIColor.clear.cgColor
            fallbackRimMask.strokeColor = UIColor.white.cgColor
            fallbackRimMask.lineWidth = 1.0
            fallbackRimLayer.mask = fallbackRimMask
            pillEffectView.layer.addSublayer(fallbackRimLayer)
        }
        pillShadowContainer.addSubview(pillEffectView)

        let contentView = pillEffectView.contentView

        // 左侧朗读标记区（无嵌套外框，均匀排布；若超出宽度自动平滑横滑）
        tagsContainer.backgroundColor = .clear
        tagsContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(tagsContainer)

        tagsScrollView.showsHorizontalScrollIndicator = false
        tagsScrollView.showsVerticalScrollIndicator = false
        tagsScrollView.alwaysBounceHorizontal = false
        tagsScrollView.delaysContentTouches = false
        tagsScrollView.contentInset = .zero
        tagsScrollView.translatesAutoresizingMaskIntoConstraints = false
        tagsContainer.addSubview(tagsScrollView)

        tagsStackView.axis = .horizontal
        tagsStackView.alignment = .center
        tagsStackView.distribution = .equalSpacing
        tagsStackView.spacing = 4
        tagsStackView.translatesAutoresizingMaskIntoConstraints = false
        tagsScrollView.addSubview(tagsStackView)

        for item in tags {
            let btn = makeTagButton(item: item)
            tagButtons.append(btn)
            tagsStackView.addArrangedSubview(btn)
        }

        fadeMaskLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor,
        ]
        fadeMaskLayer.locations = [0.0, 0.04, 0.94, 1.0]
        fadeMaskLayer.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMaskLayer.endPoint = CGPoint(x: 1, y: 0.5)

        // 竖向精致分割线（对齐 iOS 原生输入工具栏风格）
        separatorView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(separatorView)

        // 右侧收起键盘图标按钮（使用系统标准 keyboard.chevron.compact.down，光学居中微调）
        var dismissConfig = UIButton.Configuration.plain()
        dismissConfig.buttonSize = .mini
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium, scale: .medium)
        dismissConfig.image = UIImage(systemName: "keyboard.chevron.compact.down")
        dismissConfig.preferredSymbolConfigurationForImage = symbolConfig
        dismissConfig.baseForegroundColor = .label
        dismissConfig.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 3, trailing: 0)
        dismissConfig.background.backgroundColor = .clear
        dismissConfig.background.cornerRadius = (Self.pillHeight - 8) / 2
        dismissButton.configuration = dismissConfig
        dismissButton.configurationUpdateHandler = { button in
            guard var config = button.configuration else { return }
            config.baseForegroundColor = button.isHighlighted
                ? UIColor.label.withAlphaComponent(0.65)
                : UIColor.label
            config.background.backgroundColor = button.isHighlighted
                ? UIColor.label.withAlphaComponent(0.10)
                : .clear
            button.configuration = config
        }
        dismissButton.accessibilityLabel = "收起键盘"
        dismissButton.accessibilityIdentifier = "keyboard.dismiss"
        dismissButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self?.onDone()
        }, for: .touchUpInside)
        dismissButton.setContentHuggingPriority(.required, for: .horizontal)
        dismissButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(dismissButton)

        // 悬浮胶囊布局约束（展开态居中铺满安全区且限制最大宽度；收起态贴右侧紧凑显示）
        let preferredWidth = pillShadowContainer.widthAnchor.constraint(
            equalTo: safeAreaLayoutGuide.widthAnchor,
            constant: -(Self.pillHorizontalInset * 2)
        )
        preferredWidth.priority = .defaultHigh

        expandedPillConstraints = [
            pillShadowContainer.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
            pillShadowContainer.leadingAnchor.constraint(
                greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor,
                constant: Self.pillHorizontalInset
            ),
            pillShadowContainer.trailingAnchor.constraint(
                lessThanOrEqualTo: safeAreaLayoutGuide.trailingAnchor,
                constant: -Self.pillHorizontalInset
            ),
            pillShadowContainer.widthAnchor.constraint(lessThanOrEqualToConstant: Self.pillMaxWidth),
            preferredWidth,
        ]

        compactPillConstraints = [
            pillShadowContainer.trailingAnchor.constraint(
                equalTo: safeAreaLayoutGuide.trailingAnchor,
                constant: -Self.pillHorizontalInset
            ),
            pillShadowContainer.widthAnchor.constraint(equalToConstant: Self.compactPillWidth),
        ]

        let dismissTrailing = dismissButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4)
        dismissTrailingConstraint = dismissTrailing

        expandedInnerConstraints = [
            tagsContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            tagsContainer.trailingAnchor.constraint(equalTo: separatorView.leadingAnchor, constant: -8),
            tagsContainer.topAnchor.constraint(equalTo: contentView.topAnchor),
            tagsContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            separatorView.widthAnchor.constraint(equalToConstant: 1),
            separatorView.heightAnchor.constraint(equalToConstant: 22),
            separatorView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            dismissButton.leadingAnchor.constraint(equalTo: separatorView.trailingAnchor, constant: 4),
        ]

        compactInnerConstraints = [
            dismissButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
        ]

        let stackMinWidth = tagsStackView.widthAnchor.constraint(
            greaterThanOrEqualTo: tagsScrollView.frameLayoutGuide.widthAnchor
        )
        stackMinWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.barHeight),

            pillShadowContainer.heightAnchor.constraint(equalToConstant: Self.pillHeight),
            pillShadowContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            pillEffectView.topAnchor.constraint(equalTo: pillShadowContainer.topAnchor),
            pillEffectView.bottomAnchor.constraint(equalTo: pillShadowContainer.bottomAnchor),
            pillEffectView.leadingAnchor.constraint(equalTo: pillShadowContainer.leadingAnchor),
            pillEffectView.trailingAnchor.constraint(equalTo: pillShadowContainer.trailingAnchor),

            tagsScrollView.topAnchor.constraint(equalTo: tagsContainer.topAnchor),
            tagsScrollView.bottomAnchor.constraint(equalTo: tagsContainer.bottomAnchor),
            tagsScrollView.leadingAnchor.constraint(equalTo: tagsContainer.leadingAnchor),
            tagsScrollView.trailingAnchor.constraint(equalTo: tagsContainer.trailingAnchor),

            tagsStackView.topAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.topAnchor),
            tagsStackView.bottomAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.bottomAnchor),
            tagsStackView.leadingAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.leadingAnchor),
            tagsStackView.trailingAnchor.constraint(equalTo: tagsScrollView.contentLayoutGuide.trailingAnchor),
            tagsStackView.heightAnchor.constraint(equalTo: tagsScrollView.frameLayoutGuide.heightAnchor),
            stackMinWidth,

            dismissButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            dismissButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            dismissButton.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.dismissButtonWidth),
            dismissTrailing,
        ])

        applyLayoutForTagsVisibility()
    }

    private func makeTagButton(item: InlineSpeechTag) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.buttonSize = .mini
        config.title = item.label
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
        config.background.backgroundColor = .clear
        config.background.cornerRadius = (Self.pillHeight - 10) / 2
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 13.5, weight: .medium)
            return outgoing
        }

        let button = UIButton(configuration: config)
        button.configurationUpdateHandler = { btn in
            guard var current = btn.configuration else { return }
            current.baseForegroundColor = btn.isHighlighted
                ? UIColor.label.withAlphaComponent(0.65)
                : UIColor.label
            current.background.backgroundColor = btn.isHighlighted
                ? UIColor.label.withAlphaComponent(0.10)
                : .clear
            btn.configuration = current
        }
        button.accessibilityLabel = "插入\(item.label)"
        button.accessibilityHint = "在光标位置插入 \(item.tag)"
        button.addAction(UIAction { [weak self] _ in
            self?.onInsertTag(item.tag)
        }, for: .touchUpInside)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.heightAnchor.constraint(equalToConstant: Self.pillHeight - 8).isActive = true
        return button
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        if !usesNativeLiquidGlass {
            let radius = pillEffectView.bounds.height / 2
            pillEffectView.layer.cornerRadius = radius
            fallbackRimLayer.frame = pillEffectView.bounds
            let insetRect = pillEffectView.bounds.insetBy(dx: 0.5, dy: 0.5)
            fallbackRimMask.path = UIBezierPath(roundedRect: insetRect, cornerRadius: max(0, radius - 0.5)).cgPath
            pillShadowContainer.layer.shadowPath = UIBezierPath(
                roundedRect: pillShadowContainer.bounds,
                cornerRadius: pillShadowContainer.bounds.height / 2
            ).cgPath
        }

        let contentOverflows = tagsScrollView.contentSize.width > tagsScrollView.bounds.width + 1
        tagsScrollView.alwaysBounceHorizontal = contentOverflows
        if contentOverflows {
            fadeMaskLayer.frame = tagsContainer.bounds
            if tagsContainer.layer.mask !== fadeMaskLayer {
                tagsContainer.layer.mask = fadeMaskLayer
            }
        } else {
            tagsContainer.layer.mask = nil
        }
    }

    func setTagsVisible(_ visible: Bool) {
        guard showsTags != visible else { return }
        showsTags = visible
        applyLayoutForTagsVisibility()
    }

    func applyTheme(_ theme: AppTheme) {
        // 保持 iOS 原生中性悬浮玻璃外观，随系统明暗与用户外观模式自动切换
        updateSurfaceAppearance()
    }

    private func applyLayoutForTagsVisibility() {
        tagsContainer.isHidden = !showsTags
        separatorView.isHidden = !showsTags

        NSLayoutConstraint.deactivate(expandedPillConstraints)
        NSLayoutConstraint.deactivate(compactPillConstraints)
        NSLayoutConstraint.deactivate(expandedInnerConstraints)
        NSLayoutConstraint.deactivate(compactInnerConstraints)

        if showsTags {
            NSLayoutConstraint.activate(expandedPillConstraints)
            NSLayoutConstraint.activate(expandedInnerConstraints)
            dismissTrailingConstraint?.constant = -4
        } else {
            NSLayoutConstraint.activate(compactPillConstraints)
            NSLayoutConstraint.activate(compactInnerConstraints)
            dismissTrailingConstraint?.constant = 0
        }

        setNeedsLayout()
    }

    private func updateSurfaceAppearance() {
        let isDark = traitCollection.userInterfaceStyle == .dark

        separatorView.backgroundColor = isDark
            ? UIColor.white.withAlphaComponent(0.16)
            : UIColor.black.withAlphaComponent(0.12)

        if !usesNativeLiquidGlass {
            pillShadowContainer.layer.shadowColor = UIColor.black.cgColor
            pillShadowContainer.layer.shadowOpacity = isDark ? 0.36 : 0.12
            pillShadowContainer.layer.shadowRadius = 12
            pillShadowContainer.layer.shadowOffset = CGSize(width: 0, height: 4)

            fallbackRimLayer.colors = isDark
                ? [
                    UIColor.white.withAlphaComponent(0.28).cgColor,
                    UIColor.white.withAlphaComponent(0.08).cgColor,
                ]
                : [
                    UIColor.white.withAlphaComponent(0.90).cgColor,
                    UIColor.black.withAlphaComponent(0.08).cgColor,
                ]
        }
    }
}
