import UIKit
import ComponentFlow
import Display
import GZip
import LottieBinding
import LottieComponent
import SGSimpleSettings
import SwiftSignalKit

private typealias GiftLibrary = CreatorCustomGiftLibrary

final class CreatorCustomGiftEditor: UIViewController {
    private let accountId: Int64
    private let russian: Bool
    private let entry: GiftLibrary.Gift?
    private let animation: Data
    private let isImport: Bool
    private let saved: () -> Void
    private let preview = CreatorCustomGiftPreview()
    private let giftTypeControl = UISegmentedControl()
    private let collectibleFields = UIStackView()
    private let titleField = UITextField()
    private let aliasField = UITextField()
    private let modelField = UITextField()
    private let numberField = UITextField()
    private let commandExample = UILabel()
    private let patternButton = UIButton(type: .system)
    private let colorWell = UIColorWell()
    private var swatches: [UIButton] = []
    private var palette: GiftLibrary.Palette
    private var pattern: GiftLibrary.Pattern?
    private var customColor: Int32?

    init(accountId: Int64, russian: Bool, entry: CreatorCustomGiftLibrary.Gift?, initialName: String, initialAlias: String, animation: Data, isImport: Bool, saved: @escaping () -> Void) {
        self.accountId = accountId
        self.russian = russian
        self.entry = entry
        self.animation = animation
        self.isImport = isImport
        self.saved = saved
        self.palette = entry?.appearance?.palette ?? .ocean
        self.pattern = entry?.appearance?.pattern
        self.customColor = entry?.appearance?.customColor
        super.init(nibName: nil, bundle: nil)
        self.titleField.text = initialName
        self.aliasField.text = initialAlias
        self.modelField.text = entry?.appearance?.modelName ?? initialName
        self.numberField.text = String(entry?.appearance?.number ?? 1)
    }

    required init?(coder: NSCoder) { return nil }

    private func tr(_ ru: String, _ en: String) -> String { self.russian ? ru : en }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.tr("Конструктор подарка", "Gift designer")
        self.view.backgroundColor = .systemGroupedBackground
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.tr("Сохранить", "Save"), style: .done, target: self, action: #selector(self.save))

        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        let fields = UIStackView()
        fields.axis = .vertical
        fields.spacing = 14
        scroll.translatesAutoresizingMaskIntoConstraints = false
        fields.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(scroll)
        scroll.addSubview(fields)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: self.view.keyboardLayoutGuide.topAnchor),
            fields.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            fields.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            fields.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            fields.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            fields.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        self.giftTypeControl.insertSegment(withTitle: self.tr("Обычный", "Regular"), at: 0, animated: false)
        self.giftTypeControl.insertSegment(withTitle: "NFT", at: 1, animated: false)
        self.giftTypeControl.selectedSegmentIndex = self.entry?.appearance == nil ? 0 : 1
        self.giftTypeControl.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        self.giftTypeControl.addTarget(self, action: #selector(self.fieldsChanged), for: .valueChanged)
        fields.addArrangedSubview(self.row(self.tr("Тип подарка", "Gift type"), control: self.giftTypeControl))

        fields.addArrangedSubview(self.preview)
        self.preview.heightAnchor.constraint(equalToConstant: 238).isActive = true
        self.preview.setAnimation(self.animation)

        fields.addArrangedSubview(self.row(self.tr("Название подарка", "Gift name"), control: self.field(self.titleField, placeholder: self.tr("Зимний мишка", "Winter Bear"))))

        self.collectibleFields.axis = .vertical
        self.collectibleFields.spacing = 14
        fields.addArrangedSubview(self.collectibleFields)

        let swatchGrid = UIStackView()
        swatchGrid.axis = .vertical
        swatchGrid.spacing = 6
        self.colorWell.supportsAlpha = false
        self.colorWell.accessibilityLabel = self.tr("Свой цвет фона", "Custom background color")
        self.colorWell.selectedColor = self.customColor.map { UIColor(rgb: UInt32(bitPattern: $0)) }
        self.colorWell.addTarget(self, action: #selector(self.customColorChanged), for: .valueChanged)

        let columns = 6
        let palettes = GiftLibrary.Palette.allCases
        let swatchViews: [UIView] = palettes.map { palette -> UIView in
            let button = UIButton(type: .system)
            button.backgroundColor = UIColor(rgb: UInt32(bitPattern: palette.colors.inner))
            button.layer.cornerRadius = 9
            button.accessibilityLabel = palette.displayName
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.palette = palette
                self.customColor = nil
                self.colorWell.selectedColor = nil
                self.update()
            }, for: .touchUpInside)
            self.swatches.append(button)
            return button
        } + [self.colorWell]
        for offset in stride(from: 0, to: swatchViews.count, by: columns) {
            let views = Array(swatchViews[offset ..< min(offset + columns, swatchViews.count)])
            let row = UIStackView(arrangedSubviews: views + (views.count ..< columns).map { _ in UIView() })
            row.distribution = .fillEqually
            row.spacing = 6
            row.heightAnchor.constraint(equalToConstant: 44).isActive = true
            swatchGrid.addArrangedSubview(row)
        }
        self.collectibleFields.addArrangedSubview(self.row(self.tr("Фон", "Background"), control: swatchGrid))

        self.patternButton.showsMenuAsPrimaryAction = true
        self.patternButton.contentHorizontalAlignment = .leading
        self.patternButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        self.collectibleFields.addArrangedSubview(self.row(self.tr("Узор", "Pattern"), control: self.patternButton))

        let modelRow = UIStackView(arrangedSubviews: [
            self.row(self.tr("Название модели", "Model name"), control: self.field(self.modelField, placeholder: "Winter")),
            self.row(self.tr("Номер", "Number"), control: self.field(self.numberField, placeholder: "12045"))
        ])
        modelRow.distribution = .fillEqually
        modelRow.spacing = 12
        self.numberField.keyboardType = .numberPad
        self.collectibleFields.addArrangedSubview(modelRow)
        self.aliasField.autocapitalizationType = .none
        self.aliasField.autocorrectionType = .no
        self.aliasField.keyboardType = .asciiCapable
        let command = self.row(self.tr("Команда", "Command"), control: self.field(self.aliasField, placeholder: "gift winterbear"))
        self.commandExample.font = .preferredFont(forTextStyle: .footnote)
        self.commandExample.adjustsFontForContentSizeCategory = true
        self.commandExample.textColor = .secondaryLabel
        self.commandExample.numberOfLines = 0
        command.addArrangedSubview(self.commandExample)
        fields.addArrangedSubview(command)
        self.update()
    }

    private func field(_ field: UITextField, placeholder: String) -> UITextField {
        field.borderStyle = .roundedRect
        field.clearButtonMode = .whileEditing
        field.adjustsFontForContentSizeCategory = true
        field.font = .preferredFont(forTextStyle: .body)
        field.placeholder = placeholder
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.addTarget(self, action: #selector(self.fieldsChanged), for: .editingChanged)
        return field
    }

    private func row(_ title: String, control: UIView) -> UIStackView {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        let row = UIStackView(arrangedSubviews: [label, control])
        row.axis = .vertical
        row.spacing = 4
        return row
    }

    @objc private func fieldsChanged() { self.update() }

    @objc private func customColorChanged() {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard self.colorWell.selectedColor?.getRed(&r, green: &g, blue: &b, alpha: &a) == true else { return }
        func byte(_ value: CGFloat) -> Int32 { Int32((min(1, max(0, value)) * 255).rounded()) }
        self.customColor = byte(r) << 16 | byte(g) << 8 | byte(b)
        self.update()
    }

    private var appearance: GiftLibrary.Appearance? {
        guard self.giftTypeControl.selectedSegmentIndex == 1 else { return nil }
        return .init(
            modelName: (self.modelField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            number: Int32(self.numberField.text ?? "") ?? 0,
            palette: self.palette, pattern: self.pattern, customColor: self.customColor
        )
    }

    private func patternTitle(_ pattern: GiftLibrary.Pattern?) -> String {
        switch pattern {
        case nil: return self.tr("Без узора", "No pattern")
        case .star: return self.tr("Звезда", "Star")
        case .snowflake: return self.tr("Снежинка", "Snowflake")
        case .heart: return self.tr("Сердце", "Heart")
        case .crown: return self.tr("Корона", "Crown")
        case .anchor: return self.tr("Якорь", "Anchor")
        case .lightning: return self.tr("Молния", "Lightning")
        case .fire: return self.tr("Пламя", "Flame")
        case .cupcake: return self.tr("Капкейк", "Cupcake")
        case .brokenHeart: return self.tr("Разбитое сердце", "Broken Heart")
        case .vinylRecord: return self.tr("Винил", "Vinyl Record")
        case .egg: return self.tr("Яйцо", "Egg")
        case .paisley: return self.tr("Пейсли", "Paisley")
        case .trinityKnot: return self.tr("Узел троицы", "Trinity Knot")
        case .coconut: return self.tr("Кокос", "Coconut")
        case .corn: return self.tr("Кукуруза", "Corn")
        case .peakedCap: return self.tr("Фуражка", "Peaked Cap")
        case .highHeels: return self.tr("Туфли", "High Heels")
        }
    }

    private func update() {
        let appearance = self.appearance
        self.collectibleFields.isHidden = appearance == nil
        let title = (self.titleField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let alias = CreatorChatCommand.customAliasFromInput(self.aliasField.text ?? "")
        self.commandExample.text = alias.map { "gift custom \($0)" }
            ?? self.tr("Можно ввести имя или полную команду с пробелом.", "Enter a name or the full command, including the space.")
        self.preview.update(title: title.isEmpty ? self.tr("Подарок", "Gift") : title, appearance: appearance)
        self.patternButton.setTitle(self.patternTitle(self.pattern), for: .normal)
        let patterns: [GiftLibrary.Pattern?] = [nil] + GiftLibrary.Pattern.allCases.map { Optional($0) }
        self.patternButton.menu = UIMenu(children: patterns.map { option in
            UIAction(title: self.patternTitle(option), state: option == self.pattern ? .on : .off) { [weak self] _ in
                self?.pattern = option
                self?.update()
            }
        })
        for (index, button) in self.swatches.enumerated() {
            let selected = self.customColor == nil && GiftLibrary.Palette.allCases[index] == self.palette
            button.layer.borderWidth = selected ? 2 : 0
            button.layer.borderColor = UIColor.label.cgColor
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
        self.navigationItem.rightBarButtonItem?.isEnabled = !title.isEmpty && title.count <= 64
            && (appearance?.isValid ?? true)
            && alias != nil
    }

    @objc private func save() {
        do {
            try GiftLibrary.save(
                accountId: self.accountId, id: self.entry?.id, alias: self.aliasField.text ?? "",
                title: self.titleField.text ?? "", animation: self.isImport ? self.animation : nil,
                appearance: self.appearance
            )
            self.saved()
            self.navigationController?.popViewController(animated: true)
        } catch {
            let message = (error as? GiftLibrary.SaveError) == .duplicateCommand
                ? self.tr("Это имя команды уже занято.", "That command name is already in use.")
                : self.tr("Не удалось сохранить подарок.", "Could not save the gift.")
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(alert, animated: true)
        }
    }
}

private final class CreatorCustomGiftPreview: UIView {
    private final class AnimationContent: LottieComponent.Content {
        let json: Data
        init(json: Data) { self.json = json; super.init() }
        override var frameRange: Range<Double> { 0 ..< 1 }
        override func isEqual(to other: LottieComponent.Content) -> Bool { (other as? AnimationContent)?.json == self.json }
        override func load(_ f: @escaping (LottieComponent.ContentData) -> Void) -> Disposable {
            f(.animation(data: self.json))
            return EmptyDisposable
        }
    }

    private let gradient = CAGradientLayer()
    private let animation = ComponentView<Empty>()
    private let title = UILabel()
    private let model = UILabel()
    private var tiles: [UIImageView] = []
    private var pattern: GiftLibrary.Pattern?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundColor = .secondarySystemGroupedBackground
        self.layer.cornerRadius = 18
        self.clipsToBounds = true
        self.gradient.type = .radial
        self.gradient.startPoint = CGPoint(x: 0.5, y: 0.36)
        self.gradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.layer.addSublayer(self.gradient)
        self.title.font = .monospacedDigitSystemFont(ofSize: 21, weight: .semibold)
        self.title.textColor = .white
        self.model.font = .systemFont(ofSize: 13, weight: .medium)
        for label in [self.title, self.model] {
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingTail
            self.addSubview(label)
        }
    }

    required init?(coder: NSCoder) { return nil }

    func setAnimation(_ data: Data) {
        guard let json = TGGUnzipData(data, GiftLibrary.maxAnimationJSONSize),
              json.count <= Int(GiftLibrary.maxAnimationJSONSize) else { return }
        let size = CGSize(width: 156, height: 156)
        let component = LottieComponent(content: AnimationContent(json: json), startingPosition: .begin, size: size, loop: true)
        let _ = self.animation.update(transition: .immediate, component: AnyComponent(component), environment: {}, containerSize: size)
        if let view = self.animation.view {
            self.insertSubview(view, belowSubview: self.title)
        }
        self.setNeedsLayout()
    }

    func update(title: String, appearance: GiftLibrary.Appearance?) {
        self.gradient.isHidden = appearance == nil
        self.model.isHidden = appearance == nil
        self.title.textColor = appearance == nil ? .label : .white
        self.title.text = title
        if let appearance {
            let colors = appearance.colors
            self.gradient.colors = [UIColor(rgb: UInt32(bitPattern: colors.inner)).cgColor, UIColor(rgb: UInt32(bitPattern: colors.outer)).cgColor]
            if appearance.number > 0 {
                self.title.text = "\(title) #\(appearance.number)"
            }
            self.model.text = appearance.modelName
            self.model.textColor = UIColor(rgb: UInt32(bitPattern: colors.text))
        }
        let selectedPattern = appearance?.pattern
        if self.pattern != selectedPattern {
            self.pattern = selectedPattern
            self.tiles.forEach { $0.removeFromSuperview() }
            self.tiles.removeAll()
            if let selectedPattern, let image = Self.symbol(selectedPattern) {
                for _ in 0 ..< 35 {
                    let tile = UIImageView(image: image.withRenderingMode(.alwaysTemplate))
                    tile.contentMode = .scaleAspectFit
                    tile.alpha = 0.32
                    self.insertSubview(tile, at: 0)
                    self.tiles.append(tile)
                }
            }
        }
        if let color = appearance?.colors.pattern {
            let tint = UIColor(rgb: UInt32(bitPattern: color))
            self.tiles.forEach { $0.tintColor = tint }
        }
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.gradient.frame = self.bounds
        for (index, tile) in self.tiles.enumerated() {
            let row = index / 7
            let column = index % 7
            let x = self.bounds.width * (CGFloat(column) + (row.isMultiple(of: 2) ? 0.35 : 0.85)) / 7
            let y = self.bounds.height * (CGFloat(row) + 0.5) / 5
            tile.frame = CGRect(x: x - 11, y: y - 11, width: 22, height: 22)
        }
        self.animation.view?.frame = CGRect(x: self.bounds.midX - 78, y: 10, width: 156, height: 156)
        self.title.frame = CGRect(x: 12, y: 173, width: self.bounds.width - 24, height: 29)
        self.model.frame = CGRect(x: 12, y: 202, width: self.bounds.width - 24, height: 18)
    }

    private static func symbol(_ pattern: GiftLibrary.Pattern) -> UIImage? {
        guard let url = Bundle.main.url(forResource: pattern.assetName, withExtension: "tgs"),
              let data = try? Data(contentsOf: url), let json = TGGUnzipData(data, 2 * 1024 * 1024),
              let animation = makeLottieInstance(data: json, fitzModifier: .none, colorReplacements: nil),
              animation.frameCount > 0,
              let context = DrawingContext(size: CGSize(width: 64, height: 64), scale: 1, opaque: false) else { return nil }
        context.withContext { $0.clear(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        animation.renderFrame(with: animation.frameCount / 2, into: context.bytes.assumingMemoryBound(to: UInt8.self), width: 64, height: 64, bytesPerRow: Int32(context.bytesPerRow))
        return context.generateImage()
    }
}
