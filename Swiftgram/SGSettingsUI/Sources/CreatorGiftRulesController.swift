import UIKit
import AccountContext
import SGSimpleSettings
import SwiftSignalKit
import TelegramCore

final class CreatorGiftRulesController: UITableViewController {
    fileprivate let context: AccountContext
    fileprivate let accountId: Int64
    fileprivate let russian: Bool
    private let updates = DisposableSet()
    private var sources: [(id: Int64, title: String)] = []

    init(context: AccountContext, russian: Bool) {
        self.context = context
        self.accountId = context.account.peerId.id._internalGetInt64Value()
        self.russian = russian
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { return nil }
    deinit { self.updates.dispose() }

    fileprivate func tr(_ ru: String, _ en: String) -> String { self.russian ? ru : en }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.tr("Крафт и улучшения", "Crafting and upgrades")
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.close))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(self.addById))
        let payments = self.context.engine.payments
        self.updates.add(payments.keepStarGiftsUpdated().start())
        self.updates.add((combineLatest(payments.cachedStarGifts(), CreatorGiftLedger.observe(accountId: self.accountId), CreatorCustomGiftLibrary.observe(accountId: self.accountId))
        |> deliverOnMainQueue).start(next: { [weak self] catalog, ledger, custom in
            guard let self else { return }
            var sources: [Int64: String] = CreatorChatCommand.archivedGifts.mapValues { $0.title }
            let aliases = CreatorChatCommand.regularGiftAliases.sorted { ($0.key.count, $0.key) < ($1.key.count, $1.key) }
            for (alias, id) in aliases where sources[id] == nil { sources[id] = alias.capitalized }
            for item in catalog ?? [] {
                if case let .generic(gift) = item {
                    sources[gift.id] = gift.title ?? sources[gift.id] ?? String(gift.id)
                }
            }
            for record in ledger.profileGifts {
                if case let .generic(gift)? = try? JSONDecoder().decode(StarGift.self, from: record.giftData) {
                    sources[gift.id] = sources[gift.id] ?? gift.title ?? String(gift.id)
                }
            }
            for entry in custom where entry.appearance == nil { sources[entry.id] = entry.title }
            for id in ledger.configuredGiftIds where sources[id] == nil { sources[id] = String(id) }
            self.sources = sources.map { (id: $0.key, title: $0.value) }.sorted {
                let order = $0.title.localizedStandardCompare($1.title)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
            self.tableView.reloadData()
        }))
    }

    @objc private func close() { self.dismiss(animated: true) }

    @objc private func addById() {
        let alert = UIAlertController(title: self.tr("Обычный подарок", "Regular gift"), message: self.tr("Введи ID подарка или имя команды, например angelbear.", "Enter a gift ID or a command name, such as angelbear."), preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "angelbear"; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: self.tr("Выбрать", "Choose"), style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let query = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let id = CreatorChatCommand.regularGiftId(query), id > 0 else {
                let error = UIAlertController(title: self.tr("Неизвестный подарок", "Unknown gift"), message: self.tr("Проверь ID или имя команды.", "Check the ID or command name."), preferredStyle: .alert)
                error.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(error, animated: true)
                return
            }
            self.chooseOperation(id: id, title: self.sources.first(where: { $0.id == id })?.title ?? String(id))
        })
        self.present(alert, animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { self.sources.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { self.tr("Исходный подарок", "Base gift") }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let source = self.sources[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = source.title
        if let archive = CreatorChatCommand.archivedGifts[source.id] {
            cell.detailTextLabel?.text = "gift \(archive.alias) · \(source.id)"
        } else {
            cell.detailTextLabel?.text = String(source.id)
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let source = self.sources[indexPath.row]
        self.chooseOperation(id: source.id, title: source.title)
    }

    private func chooseOperation(id: Int64, title: String) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        for (operation, name) in [(CreatorGiftOutcomeRule.Operation.upgrade, self.tr("Улучшение", "Upgrade")), (.craft, self.tr("Крафт", "Craft"))] {
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in
                guard let self else { return }
                self.navigationController?.pushViewController(CreatorGiftRuleEditor(context: self.context, russian: self.russian, giftId: id, operation: operation, name: name), animated: true)
            })
        }
        alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
        self.present(alert, animated: true)
    }
}

private final class CreatorGiftRuleEditor: UITableViewController {
    private typealias Rule = CreatorGiftOutcomeRule
    private typealias Model = Rule.Model
    private let context: AccountContext
    private let accountId: Int64
    private let russian: Bool
    private let giftId: Int64
    private let operation: CreatorGiftOutcomeRule.Operation
    private let updates = DisposableSet()
    private var rule: Rule
    private var custom: [CreatorCustomGiftLibrary.Gift] = []
    private var official: [(Model, String)] = []

    init(context: AccountContext, russian: Bool, giftId: Int64, operation: CreatorGiftOutcomeRule.Operation, name: String) {
        self.context = context
        let accountId = context.account.peerId.id._internalGetInt64Value()
        self.accountId = accountId
        self.russian = russian
        self.giftId = giftId
        self.operation = operation
        self.rule = CreatorGiftLedger.currentOutcomeRule(accountId: accountId, giftId: giftId, operation: operation) ?? CreatorGiftOutcomeRule()
        super.init(style: .insetGrouped)
        self.title = name
    }

    required init?(coder: NSCoder) { return nil }
    deinit { self.updates.dispose() }

    private func tr(_ ru: String, _ en: String) -> String { self.russian ? ru : en }

    override func viewDidLoad() {
        super.viewDidLoad()
        let save = UIBarButtonItem(title: self.tr("Сохранить", "Save"), style: .done, target: self, action: #selector(self.save))
        let library = UIBarButtonItem(title: "TGS", style: .plain, target: self, action: #selector(self.openLibrary))
        library.accessibilityLabel = self.tr("Загрузить свою модель", "Import a model")
        self.navigationItem.rightBarButtonItems = [save, library]
        self.refresh()
        self.updates.add(CreatorCustomGiftLibrary.observe(accountId: self.accountId).start(next: { [weak self] gifts in
            self?.custom = gifts
            self?.refresh()
        }))
        if self.giftId > 0 {
            self.updates.add((self.context.sharedContext.creatorGiftOfficialModels(context: self.context, giftId: self.giftId)
            |> deliverOnMainQueue).start(next: { [weak self] attributes in
                var seen = Set<Int64>()
                self?.official = attributes.compactMap { attribute in
                    guard case let .model(name, file, _, _) = attribute, seen.insert(file.fileId.id).inserted else { return nil }
                    return (.official(file.fileId.id), name)
                }
                self?.refresh()
            }))
        }
    }

    private var models: [(Model, String)] {
        var result: [(Model, String)] = [(.original, self.tr("Исходная модель", "Original model"))]
        result += self.context.sharedContext.creatorGiftBundledModels(giftId: self.giftId).map { (.bundled($0), $0) }
        result += self.official
        result += self.custom.map { (.custom($0.id), $0.appearance?.modelName ?? $0.title) }
        let known = Set(result.map { $0.0 })
        result += self.rule.options.filter { !known.contains($0.model) }.map { ($0.model, self.tr("Модель недоступна", "Unavailable model")) }
        return result
    }

    private func refresh() {
        self.navigationItem.rightBarButtonItems?.first?.isEnabled = self.rule.isValid
        self.tableView.reloadData()
    }

    @objc private func openLibrary() {
        let library = CreatorCustomGiftController(accountId: self.accountId, russian: self.russian)
        self.present(UINavigationController(rootViewController: library), animated: true)
    }

    @objc private func save() {
        guard self.rule.isValid else { return }
        CreatorGiftLedger.setOutcomeRule(self.rule, for: self.giftId, operation: self.operation, accountId: self.accountId)
        self.navigationController?.popViewController(animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 4 : self.models.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? self.tr("Настройки", "Settings") : self.tr("Модели и шансы", "Models and odds")
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return section == 1 ? self.tr("Шанс считается от суммы весов. Вес 0 убирает модель. Свои TGS можно добавить в разделе «Свои подарки».", "Odds are relative to the total weight. Set a weight to 0 to remove a model. Import your TGS models under Custom gifts.") : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        if indexPath.section == 0 {
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = self.tr("Цена", "Price")
                cell.detailTextLabel?.text = "★ \(self.rule.price)"
            case 1:
                cell.textLabel?.text = self.tr("Фон", "Backdrop")
                cell.detailTextLabel?.text = self.rule.palette?.displayName ?? self.tr("От модели", "From model")
            case 2:
                cell.textLabel?.text = self.tr("Узор", "Pattern")
                cell.detailTextLabel?.text = self.rule.pattern?.displayName ?? self.tr("От модели", "From model")
            default:
                cell.textLabel?.text = self.tr("Сбросить правило", "Reset rule")
                cell.textLabel?.textColor = .systemRed
            }
        } else {
            let (model, name) = self.models[indexPath.row]
            cell.textLabel?.text = name
            if let weight = self.rule.options.first(where: { $0.model == model })?.weight, self.rule.totalWeight > 0 {
                let percent = Double(weight) / Double(self.rule.totalWeight)
                let formatter = NumberFormatter()
                formatter.numberStyle = .percent
                formatter.maximumFractionDigits = 2
                let label = formatter.string(from: NSNumber(value: percent)) ?? ""
                cell.detailTextLabel?.text = "\(label) · \(weight)"
            } else {
                cell.detailTextLabel?.text = self.tr("Выключена", "Excluded")
            }
        }
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 {
            let (model, name) = self.models[indexPath.row]
            let weight = self.rule.options.first(where: { $0.model == model })?.weight ?? 0
            self.editNumber(title: name, message: self.tr("Вес от 0 до 10 000. Ноль исключает модель.", "Weight from 0 to 10,000. Zero excludes the model."), value: Int64(weight), limit: Int64(Rule.weightLimit)) { [weak self] value in
                guard let self else { return }
                self.rule.options.removeAll { $0.model == model }
                if value > 0 { self.rule.options.append(.init(model: model, weight: Int(value))) }
            }
            return
        }
        switch indexPath.row {
        case 0:
            self.editNumber(title: self.tr("Цена в звёздах", "Price in Stars"), message: self.tr("Списывается с баланса Creator Mode.", "Charged to the Creator Mode balance."), value: self.rule.price, limit: CreatorChatCommand.maximumStars) { [weak self] value in
                self?.rule.price = value
            }
        case 1:
            let palettes = CreatorCustomGiftLibrary.Palette.allCases
            self.showChoices(title: self.tr("Фон", "Backdrop"), names: palettes.map(\.displayName)) { [weak self] index in
                self?.rule.palette = index.map { palettes[$0] }
            }
        case 2:
            let patterns = CreatorCustomGiftLibrary.Pattern.allCases
            self.showChoices(title: self.tr("Узор", "Pattern"), names: patterns.map(\.displayName)) { [weak self] index in
                self?.rule.pattern = index.map { patterns[$0] }
            }
        default:
            let alert = UIAlertController(title: self.tr("Сбросить правило?", "Reset rule?"), message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: self.tr("Сбросить", "Reset"), style: .destructive) { [weak self] _ in
                guard let self else { return }
                CreatorGiftLedger.setOutcomeRule(nil, for: self.giftId, operation: self.operation, accountId: self.accountId)
                self.navigationController?.popViewController(animated: true)
            })
            self.present(alert, animated: true)
        }
    }

    private func showChoices(title: String, names: [String], apply: @escaping (Int?) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: self.tr("От модели", "From model"), style: .default) { [weak self] _ in apply(nil); self?.refresh() })
        for (index, name) in names.enumerated() {
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in apply(index); self?.refresh() })
        }
        alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
        alert.popoverPresentationController?.sourceView = self.tableView
        alert.popoverPresentationController?.sourceRect = self.tableView.bounds
        self.present(alert, animated: true)
    }

    private func editNumber(title: String, message: String, value: Int64, limit: Int64, apply: @escaping (Int64) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { $0.text = String(value); $0.keyboardType = .numberPad }
        alert.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
        let done = UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            guard let number = Int64(alert?.textFields?.first?.text ?? ""), (0 ... limit).contains(number) else { return }
            apply(number)
            self?.refresh()
        }
        alert.textFields?.first?.addAction(UIAction { [weak alert, weak done] _ in
            done?.isEnabled = Int64(alert?.textFields?.first?.text ?? "").map { (0 ... limit).contains($0) } ?? false
        }, for: .editingChanged)
        alert.addAction(done)
        self.present(alert, animated: true)
    }
}
