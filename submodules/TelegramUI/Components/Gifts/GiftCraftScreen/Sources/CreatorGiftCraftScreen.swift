import AsyncDisplayKit
import UIKit
import Display
import ComponentFlow
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import GiftViewScreen

public final class CreatorGiftCraftScreen: ViewController {
    private let context: AccountContext
    private let gifts: [ProfileGiftsContext.State.StarGift]
    private let price: Int64
    private let craft: ([Int]) -> Signal<StarGift.UniqueGift?, NoError>
    private let presentationData: PresentationData
    private let table = ComponentView<Empty>()
    private let hint = UILabel()
    private let button = UIButton(type: .system)
    private let request = MetaDisposable()
    private var selected: [Int32: Int] = [0: 0]
    private var layout: ContainerViewLayout?
    private var isLoading = false
    private var isCrafting = false
    private var result: StarGift.UniqueGift?

    public init(context: AccountContext, gifts: [ProfileGiftsContext.State.StarGift], price: Int64, craft: @escaping ([Int]) -> Signal<StarGift.UniqueGift?, NoError>) {
        self.context = context
        self.gifts = gifts
        self.price = price
        self.craft = craft
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.presentationData = presentationData
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentationData))
        self.title = presentationData.strings.Gift_View_Context_Craft
        self.attemptNavigation = { [weak self] _ in
            guard let self else { return true }
            return !self.isCrafting
        }
    }

    required public init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.request.dispose()
    }

    public override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let theme = self.presentationData.theme
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.hint.font = .systemFont(ofSize: 15)
        self.hint.textColor = theme.list.itemSecondaryTextColor
        self.hint.textAlignment = .center
        self.hint.numberOfLines = 0
        self.button.backgroundColor = theme.list.itemCheckColors.fillColor
        self.button.setTitleColor(theme.list.itemCheckColors.foregroundColor, for: .normal)
        self.button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.button.layer.cornerRadius = 14
        self.button.addTarget(self, action: #selector(self.commit), for: .touchUpInside)
        self.displayNode.view.addSubview(self.hint)
        self.displayNode.view.addSubview(self.button)
        self.displayNodeDidLoad()
    }

    public override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.layout = layout
        self.update(transition: ComponentTransition(transition))
    }

    private func update(transition: ComponentTransition) {
        guard let layout = self.layout else { return }
        let strings = self.presentationData.strings
        let russian = strings.baseLanguageCode.hasPrefix("ru")
        let width = layout.size.width
        let bottom = layout.size.height - layout.safeInsets.bottom - 16
        let tableSize = CGSize(width: width, height: 320)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let tableY = max(top, top + (bottom - top - tableSize.height - 100) / 2)
        let inputs = self.selected.compactMapValues { index -> StarGift.Gift? in
            guard self.gifts.indices.contains(index), case let .generic(gift) = self.gifts[index].gift else { return nil }
            return gift
        }
        let result = self.result
        let _ = self.table.update(
            transition: transition,
            component: AnyComponent(CraftTableComponent(
                context: self.context, gifts: [:], localGifts: inputs,
                buttonColor: self.presentationData.theme.list.itemCheckColors.fillColor,
                isCrafting: result != nil, result: result.map { .localGift($0) },
                select: { [weak self] index in self?.select(index) },
                remove: { [weak self] index in
                    guard let self, !self.isLoading, self.result == nil else { return }
                    self.selected.removeValue(forKey: index)
                    self.update(transition: .spring(duration: 0.3))
                },
                willFinish: { _ in },
                finished: { [weak self] _ in
                    guard let self, self.isCrafting, let result else { return }
                    self.isCrafting = false
                    self.push(GiftViewScreen(context: self.context, subject: .uniqueGift(result, nil)))
                    self.updateButton()
                }
            )),
            environment: {},
            containerSize: tableSize
        )
        if let view = self.table.view {
            if view.superview == nil { self.displayNode.view.insertSubview(view, belowSubview: self.hint) }
            transition.setFrame(view: view, frame: CGRect(origin: CGPoint(x: 0, y: tableY), size: tableSize))
        }
        self.hint.text = russian ? "Выбери от 2 до 4 подарков одного вида" : "Choose 2 to 4 gifts of the same kind"
        self.hint.frame = CGRect(x: 20, y: bottom - 100, width: width - 40, height: 42)
        self.button.frame = CGRect(x: 16, y: bottom - 50, width: width - 32, height: 50)
        self.updateButton()
    }

    private func updateButton() {
        let strings = self.presentationData.strings
        let russian = strings.baseLanguageCode.hasPrefix("ru")
        let running = self.isLoading || self.isCrafting
        let title: String
        if running {
            title = russian ? "Изготавливаем…" : "Crafting…"
        } else if self.result != nil {
            title = russian ? "Посмотреть подарок" : "View gift"
        } else {
            title = self.price > 0 ? "\(strings.Gift_View_Context_Craft) · ★ \(self.price)" : "\(strings.Gift_View_Context_Craft) · \(self.selected.count)/4"
        }
        self.button.setTitle(title, for: .normal)
        self.button.isEnabled = !running && self.selected.count >= 2
        self.button.alpha = self.button.isEnabled ? 1 : 0.55
    }

    private func select(_ index: Int32) {
        guard index != 0, !self.isLoading, !self.isCrafting, self.result == nil else { return }
        let strings = self.presentationData.strings
        let used = Set(self.selected.values)
        let choices = self.gifts.indices.filter { !used.contains($0) }
        guard !choices.isEmpty else { return }
        let sheet = ActionSheetController(presentationData: self.presentationData)
        let items: [ActionSheetItem] = choices.map { materialIndex in
            let gift = self.gifts[materialIndex]
            let date = Date(timeIntervalSince1970: TimeInterval(gift.date))
            let timestamp = DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .short)
            let caption = gift.text?.components(separatedBy: .newlines).first ?? strings.Notification_Gift
            return ActionSheetButtonItem(title: "\(caption.prefix(45)) · \(timestamp)", color: .accent, action: { [weak self, weak sheet] in
                sheet?.dismissAnimated()
                guard let self else { return }
                self.selected[index] = materialIndex
                self.update(transition: .spring(duration: 0.3))
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })
        ])])
        self.present(sheet, in: .window(.root))
    }

    @objc private func commit() {
        if let result = self.result {
            self.push(GiftViewScreen(context: self.context, subject: .uniqueGift(result, nil)))
            return
        }
        guard !self.isLoading, !self.isCrafting, self.selected.count >= 2 else { return }
        let materials = self.selected.keys.sorted().filter { $0 != 0 }.compactMap { self.selected[$0] }
        self.isLoading = true
        self.updateButton()
        self.request.set((self.craft(materials)
        |> deliverOnMainQueue).start(next: { [weak self] result in
            guard let self else { return }
            self.isLoading = false
            guard let result else {
                self.updateButton()
                let strings = self.presentationData.strings
                let alert = UIAlertController(title: nil, message: strings.Gift_Craft_Error_NotAvailable, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: strings.Common_OK, style: .default))
                self.present(alert, animated: true)
                return
            }
            self.result = result
            self.isCrafting = true
            self.update(transition: .spring(duration: 0.6))
        }))
    }
}
