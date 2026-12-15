import SwiftUI
import UIKit

struct InlineSpeechTag: Equatable, Hashable {
    let label: String
    let tag: String

    static var gemini38Tags: [InlineSpeechTag] {
        InlineSpeechTagCategory.gemini38Categories.flatMap(\.tags)
    }
}

struct InlineSpeechTagCategory: Equatable, Identifiable {
    let id: String
    let title: String
    let tags: [InlineSpeechTag]

    /// 完整覆盖 Gemini 3.8 Flash TTS 官方文档（Vocal bursts & Pauses）与 AI Studio 开发者指南中的内联标记
    static let gemini38Categories: [InlineSpeechTagCategory] = [
        InlineSpeechTagCategory(
            id: "pauses",
            title: "停顿",
            tags: [
                InlineSpeechTag(label: "短停顿", tag: "<short pause>"),
                InlineSpeechTag(label: "长停顿", tag: "<long pause>"),
            ]
        ),
        InlineSpeechTagCategory(
            id: "breathing",
            title: "呼吸",
            tags: [
                InlineSpeechTag(label: "换气", tag: "<breath>"),
                InlineSpeechTag(label: "深呼吸", tag: "<heavy breath>"),
                InlineSpeechTag(label: "呼气", tag: "<exhales>"),
                InlineSpeechTag(label: "喘息", tag: "<pant>"),
                InlineSpeechTag(label: "叹气", tag: "<sigh>"),
                InlineSpeechTag(label: "松口气", tag: "<phew>"),
                InlineSpeechTag(label: "低语", tag: "<whispers>"),
            ]
        ),
        InlineSpeechTagCategory(
            id: "laughter",
            title: "笑声",
            tags: [
                InlineSpeechTag(label: "大笑", tag: "<laugh>"),
                InlineSpeechTag(label: "轻笑", tag: "<chuckle>"),
                InlineSpeechTag(label: "咯咯笑", tag: "<giggle>"),
                InlineSpeechTag(label: "窃笑", tag: "<snicker>"),
                InlineSpeechTag(label: "呵呵笑", tag: "<hehe>"),
                InlineSpeechTag(label: "嘎嘎笑", tag: "<cackle>"),
            ]
        ),
        InlineSpeechTagCategory(
            id: "reactions",
            title: "反应",
            tags: [
                InlineSpeechTag(label: "倒吸气", tag: "<gasp>"),
                InlineSpeechTag(label: "咳嗽", tag: "<cough>"),
                InlineSpeechTag(label: "打喷嚏", tag: "<sneeze>"),
                InlineSpeechTag(label: "清嗓子", tag: "<throat-clearing>"),
                InlineSpeechTag(label: "嗤鼻", tag: "<snort>"),
                InlineSpeechTag(label: "轻嗤", tag: "<pff>"),
                InlineSpeechTag(label: "咂舌", tag: "<tsk>"),
                InlineSpeechTag(label: "打哈欠", tag: "<yawn>"),
            ]
        ),
        InlineSpeechTagCategory(
            id: "crying",
            title: "哭吟",
            tags: [
                InlineSpeechTag(label: "抽泣", tag: "<sob>"),
                InlineSpeechTag(label: "哭泣", tag: "<cry>"),
                InlineSpeechTag(label: "呜咽", tag: "<whimper>"),
                InlineSpeechTag(label: "呻吟", tag: "<groan>"),
                InlineSpeechTag(label: "哀吟", tag: "<moan>"),
                InlineSpeechTag(label: "闷哼", tag: "<grunt>"),
            ]
        ),
        InlineSpeechTagCategory(
            id: "shouting",
            title: "喊吼",
            tags: [
                InlineSpeechTag(label: "欢呼", tag: "<cheer>"),
                InlineSpeechTag(label: "大喊", tag: "<shout>"),
                InlineSpeechTag(label: "尖叫", tag: "<scream>"),
                InlineSpeechTag(label: "尖啸", tag: "<shriek>"),
                InlineSpeechTag(label: "抓狂", tag: "<argh>"),
                InlineSpeechTag(label: "低吼", tag: "<growl>"),
                InlineSpeechTag(label: "怒哼", tag: "<grr>"),
                InlineSpeechTag(label: "嘶声", tag: "<hiss>"),
            ]
        ),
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
    let tagCategories: [InlineSpeechTagCategory]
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

        // 键盘上方 iOS 原生悬浮胶囊工具栏（一级分类名 + 二级菜单插入标记 + 竖向分割线 + 收起键盘图标）
        let accessory = KeyboardTagAccessoryView(
            categories: tagCategories,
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
            accessoryView?.resetToCategories(animated: false)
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

/// 允许在 UIButton 等 UIControl 上直接横向拖动滚动的标签条滚动容器
/// （UIKit 默认 `touchesShouldCancel(in:)` 对 UIControl 返回 false，
/// 在 `delaysContentTouches = false` 时会导致按在按钮上完全无法滑动）
final class TagStripScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        if view is UIControl {
            return true
        }
        return super.touchesShouldCancel(in: view)
    }
}

/// iOS 原生悬浮毛玻璃胶囊键盘工具栏（总高 56pt，内置 46pt 悬浮胶囊）：
/// - iOS 26+ 使用原生 Liquid Glass (`UIGlassEffect`) 与胶囊圆角配置
/// - iOS 17–18 自动回退至系统毛玻璃材质 + 高光描边 + 轻柔投影，保持一致的悬浮质感
/// - 一级态：居中悬浮胶囊展示 `[ 停顿  呼吸  笑声  反应  哭吟  喊吼 | 收起键盘图标 ]`
/// - 二级态：点击任意分类后原地切换为 `[ ‹ | 该分类具体标记（纯中文） | 收起键盘图标 ]`，右侧收起键保持不变
/// - 不支持内联标记模型时：右侧紧凑悬浮胶囊仅展示 `[ 收起键盘图标 ]`
final class KeyboardTagAccessoryView: UIInputView, UIScrollViewDelegate {
    private static let barHeight: CGFloat = 56
    private static let pillHeight: CGFloat = 46
    private static let pillHorizontalInset: CGFloat = 14
    private static let pillMaxWidth: CGFloat = 440
    private static let compactPillWidth: CGFloat = 56
    private static let dismissButtonWidth: CGFloat = 50
    private static let backButtonWidth: CGFloat = 38

    private let pillShadowContainer = UIView()
    private let pillEffectView: UIVisualEffectView
    private let fallbackRimLayer = CAGradientLayer()
    private let fallbackRimMask = CAShapeLayer()
    private let usesNativeLiquidGlass: Bool

    private let backButton = UIButton(type: .system)
    private let backSeparatorView = UIView()
    private let tagsContainer = UIView()
    private let tagsScrollView = TagStripScrollView()
    private let tagsStackView = UIStackView()
    private let fadeMaskLayer = CAGradientLayer()
    private let separatorView = UIView()
    private let dismissButton = UIButton(type: .system)

    private let categories: [InlineSpeechTagCategory]
    private let onInsertTag: (String) -> Void
    private let onDone: () -> Void
    private var activeCategory: InlineSpeechTagCategory?
    private var showsTags = true

    private var expandedPillConstraints: [NSLayoutConstraint] = []
    private var compactPillConstraints: [NSLayoutConstraint] = []
    private var expandedInnerConstraints: [NSLayoutConstraint] = []
    private var compactInnerConstraints: [NSLayoutConstraint] = []
    private var level1LeadingConstraints: [NSLayoutConstraint] = []
    private var level2LeadingConstraints: [NSLayoutConstraint] = []
    private var stackMinWidthConstraint: NSLayoutConstraint?
    private var dismissTrailingConstraint: NSLayoutConstraint?

    init(
        categories: [InlineSpeechTagCategory],
        onInsertTag: @escaping (String) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.categories = categories
        self.onInsertTag = onInsertTag
        self.onDone = onDone

        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            // 胶囊内部包含多个独立按钮与横向滚动条，关闭容器级交互形变避免抢占滑动手势
            glass.isInteractive = false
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

        setupUI()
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

    private func setupUI() {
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

        // 二级态最左侧返回一级分类按钮（默认隐藏，进入二级分类时显示）
        var backConfig = UIButton.Configuration.plain()
        backConfig.buttonSize = .mini
        let backSymbol = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold, scale: .medium)
        backConfig.image = UIImage(systemName: "chevron.left")
        backConfig.preferredSymbolConfigurationForImage = backSymbol
        backConfig.baseForegroundColor = .label
        backConfig.contentInsets = .zero
        backConfig.background.backgroundColor = .clear
        backConfig.background.cornerRadius = (Self.pillHeight - 8) / 2
        backButton.configuration = backConfig
        backButton.configurationUpdateHandler = { button in
            guard var config = button.configuration else { return }
            config.baseForegroundColor = button.isHighlighted
                ? UIColor.label.withAlphaComponent(0.60)
                : UIColor.label
            config.background.backgroundColor = button.isHighlighted
                ? UIColor.label.withAlphaComponent(0.10)
                : .clear
            button.configuration = config
        }
        backButton.accessibilityLabel = "返回分类"
        backButton.accessibilityIdentifier = "keyboard.back"
        backButton.addAction(UIAction { [weak self] _ in
            UISelectionFeedbackGenerator().selectionChanged()
            self?.resetToCategories(animated: true)
        }, for: .touchUpInside)
        backButton.setContentHuggingPriority(.required, for: .horizontal)
        backButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(backButton)

        backSeparatorView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(backSeparatorView)

        // 中部内容区（一级态均匀排布分类名；二级态平滑横滑展示该分类下的具体中文标记）
        tagsContainer.backgroundColor = .clear
        tagsContainer.clipsToBounds = true
        tagsContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(tagsContainer)

        tagsScrollView.delegate = self
        tagsScrollView.accessibilityIdentifier = "keyboard.tagsScrollView"
        tagsScrollView.showsHorizontalScrollIndicator = false
        tagsScrollView.showsVerticalScrollIndicator = false
        tagsScrollView.alwaysBounceHorizontal = false
        tagsScrollView.isScrollEnabled = true
        tagsScrollView.isDirectionalLockEnabled = true
        tagsScrollView.canCancelContentTouches = true
        tagsScrollView.delaysContentTouches = false
        tagsScrollView.clipsToBounds = true
        tagsScrollView.contentInset = .zero
        tagsScrollView.translatesAutoresizingMaskIntoConstraints = false
        tagsContainer.addSubview(tagsScrollView)

        tagsStackView.axis = .horizontal
        tagsStackView.alignment = .center
        tagsStackView.distribution = .equalSpacing
        tagsStackView.spacing = 4
        tagsStackView.translatesAutoresizingMaskIntoConstraints = false
        tagsScrollView.addSubview(tagsStackView)

        fadeMaskLayer.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMaskLayer.endPoint = CGPoint(x: 1, y: 0.5)

        // 右侧竖向精致分割线（对齐 iOS 原生输入工具栏风格）
        separatorView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(separatorView)

        // 右侧收起键盘图标按钮（使用系统标准 keyboard.chevron.compact.down，光学居中微调，一级/二级态均保持不变）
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
            tagsContainer.trailingAnchor.constraint(equalTo: separatorView.leadingAnchor, constant: -8),
            tagsContainer.topAnchor.constraint(equalTo: contentView.topAnchor),
            tagsContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            separatorView.widthAnchor.constraint(equalToConstant: 1),
            separatorView.heightAnchor.constraint(equalToConstant: 22),
            separatorView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            dismissButton.leadingAnchor.constraint(equalTo: separatorView.trailingAnchor, constant: 4),
        ]

        level1LeadingConstraints = [
            tagsContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
        ]

        level2LeadingConstraints = [
            backButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            backButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            backButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            backButton.widthAnchor.constraint(equalToConstant: Self.backButtonWidth),
            backSeparatorView.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 2),
            backSeparatorView.widthAnchor.constraint(equalToConstant: 1),
            backSeparatorView.heightAnchor.constraint(equalToConstant: 20),
            backSeparatorView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            tagsContainer.leadingAnchor.constraint(equalTo: backSeparatorView.trailingAnchor, constant: 6),
        ]

        compactInnerConstraints = [
            dismissButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
        ]

        let stackMinWidth = tagsStackView.widthAnchor.constraint(
            greaterThanOrEqualTo: tagsScrollView.frameLayoutGuide.widthAnchor
        )
        stackMinWidth.priority = .defaultHigh
        stackMinWidthConstraint = stackMinWidth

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

            dismissButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            dismissButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            dismissButton.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.dismissButtonWidth),
            dismissTrailing,
        ])

        rebuildToolbarItems()
        applyLayoutForTagsVisibility()
    }

    private func makePillTextButton(
        title: String,
        horizontalInset: CGFloat,
        accessibilityIdentifier: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.buttonSize = .mini
        config.title = title
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: horizontalInset, bottom: 6, trailing: horizontalInset)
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
        button.accessibilityIdentifier = accessibilityIdentifier
        button.accessibilityLabel = accessibilityLabel
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.heightAnchor.constraint(equalToConstant: Self.pillHeight - 8).isActive = true
        return button
    }

    private func selectCategory(_ category: InlineSpeechTagCategory, animated: Bool) {
        activeCategory = category
        transitionToolbarItems(animated: animated)
    }

    func resetToCategories(animated: Bool) {
        guard activeCategory != nil else { return }
        activeCategory = nil
        transitionToolbarItems(animated: animated)
    }

    private func transitionToolbarItems(animated: Bool) {
        let apply = {
            self.rebuildToolbarItems()
            self.applyLayoutForTagsVisibility()
            self.layoutIfNeeded()
            self.tagsScrollView.layoutIfNeeded()
            self.updateScrollFadeMask()
        }
        if animated {
            UIView.transition(
                with: pillEffectView.contentView,
                duration: 0.16,
                options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: apply
            )
        } else {
            apply()
        }
    }

    private func rebuildToolbarItems() {
        for subview in tagsStackView.arrangedSubviews {
            tagsStackView.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        tagsScrollView.setContentOffset(.zero, animated: false)

        if let category = activeCategory {
            // 二级态：显示该分类下所有具体标记（仅中文名），超过宽度可平滑横滑
            tagsStackView.distribution = .fill
            tagsStackView.spacing = 4
            tagsScrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 8)
            stackMinWidthConstraint?.isActive = false
            for item in category.tags {
                let btn = makePillTextButton(
                    title: item.label,
                    horizontalInset: 6,
                    accessibilityIdentifier: "keyboard.tag.\(item.tag)",
                    accessibilityLabel: "插入\(item.label)"
                ) { [weak self] in
                    self?.onInsertTag(item.tag)
                }
                tagsStackView.addArrangedSubview(btn)
            }
        } else {
            // 一级态：均匀排布全部分类名
            tagsStackView.distribution = .equalSpacing
            tagsStackView.spacing = 4
            tagsScrollView.contentInset = .zero
            stackMinWidthConstraint?.isActive = true
            for category in categories {
                let btn = makePillTextButton(
                    title: category.title,
                    horizontalInset: 6,
                    accessibilityIdentifier: "keyboard.category.\(category.id)",
                    accessibilityLabel: "\(category.title)分类"
                ) { [weak self] in
                    UISelectionFeedbackGenerator().selectionChanged()
                    self?.selectCategory(category, animated: true)
                }
                tagsStackView.addArrangedSubview(btn)
            }
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateScrollFadeMask()
    }

    private func updateScrollFadeMask() {
        let maxOffset = tagsScrollView.contentSize.width
            + tagsScrollView.contentInset.right
            - tagsScrollView.bounds.width
        let contentOverflows = maxOffset > 1
        tagsScrollView.alwaysBounceHorizontal = contentOverflows
        guard contentOverflows, tagsContainer.bounds.width > 0 else {
            tagsContainer.layer.mask = nil
            return
        }

        let offsetX = tagsScrollView.contentOffset.x
        let fadeLeading = offsetX > 2
        let fadeTrailing = offsetX < maxOffset - 2

        fadeMaskLayer.frame = tagsContainer.bounds
        fadeMaskLayer.colors = [
            (fadeLeading ? UIColor.clear : UIColor.black).cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            (fadeTrailing ? UIColor.clear : UIColor.black).cgColor,
        ]
        fadeMaskLayer.locations = [0.0, 0.06, 0.92, 1.0]
        if tagsContainer.layer.mask !== fadeMaskLayer {
            tagsContainer.layer.mask = fadeMaskLayer
        }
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

        updateScrollFadeMask()
    }

    func setTagsVisible(_ visible: Bool) {
        guard showsTags != visible else { return }
        showsTags = visible
        if !visible {
            activeCategory = nil
            rebuildToolbarItems()
        }
        applyLayoutForTagsVisibility()
    }

    func applyTheme(_ theme: AppTheme) {
        // 保持 iOS 原生中性悬浮玻璃外观，随系统明暗与用户外观模式自动切换
        updateSurfaceAppearance()
    }

    private func applyLayoutForTagsVisibility() {
        let isLevel2 = showsTags && activeCategory != nil
        backButton.isHidden = !isLevel2
        backSeparatorView.isHidden = !isLevel2
        tagsContainer.isHidden = !showsTags
        separatorView.isHidden = !showsTags

        NSLayoutConstraint.deactivate(expandedPillConstraints)
        NSLayoutConstraint.deactivate(compactPillConstraints)
        NSLayoutConstraint.deactivate(expandedInnerConstraints)
        NSLayoutConstraint.deactivate(compactInnerConstraints)
        NSLayoutConstraint.deactivate(level1LeadingConstraints)
        NSLayoutConstraint.deactivate(level2LeadingConstraints)

        if showsTags {
            NSLayoutConstraint.activate(expandedPillConstraints)
            NSLayoutConstraint.activate(expandedInnerConstraints)
            NSLayoutConstraint.activate(isLevel2 ? level2LeadingConstraints : level1LeadingConstraints)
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
        let dividerColor = isDark
            ? UIColor.white.withAlphaComponent(0.16)
            : UIColor.black.withAlphaComponent(0.12)

        separatorView.backgroundColor = dividerColor
        backSeparatorView.backgroundColor = dividerColor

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
