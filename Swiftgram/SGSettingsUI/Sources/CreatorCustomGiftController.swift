import UIKit
import UniformTypeIdentifiers
import GZip
import LottieBinding
import SGSimpleSettings

final class CreatorCustomGiftController: UITableViewController, UIDocumentPickerDelegate {
    private let accountId: Int64
    private let russian: Bool
    private var gifts: [CreatorCustomGiftLibrary.Gift] = []
    private var importing = false

    init(accountId: Int64, russian: Bool) {
        self.accountId = accountId
        self.russian = russian
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { return nil }

    private func tr(_ ru: String, _ en: String) -> String { self.russian ? ru : en }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.tr("Свои подарки", "Custom gifts")
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.close))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.tr("Импорт TGS", "Import TGS"), style: .plain, target: self, action: #selector(self.openPicker))
        self.refresh()
    }

    @objc private func close() { self.dismiss(animated: true) }

    @objc private func openPicker() {
        let type = UTType(filenameExtension: "tgs") ?? .data
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [type, .data], asCopy: true)
        picker.delegate = self
        self.present(picker, animated: true)
    }

    private func refresh() {
        do {
            self.gifts = try CreatorCustomGiftLibrary.load(accountId: self.accountId)
            self.tableView.reloadData()
        } catch {
            self.alert(self.tr("Не удалось открыть список подарков.", "Could not load the gift library."))
        }
        self.navigationItem.rightBarButtonItem?.isEnabled = !self.importing
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { self.gifts.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return self.tr("Импортируйте готовый .tgs и задайте имя команды. Пример: gift custom winterbear Для тебя", "Import a .tgs and choose a command name. Example: gift custom winterbear For you")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let gift = self.gifts[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = gift.title
        cell.detailTextLabel?.text = "gift custom \(gift.alias)"
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !self.importing else { return }
        let gift = self.gifts[indexPath.row]
        self.edit(id: gift.id, title: gift.title, alias: gift.alias, animation: nil)
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let id = self.gifts[indexPath.row].id
        let action = UIContextualAction(style: .destructive, title: self.tr("Удалить", "Delete")) { [weak self] _, _, done in
            guard let self else { done(false); return }
            do {
                try CreatorCustomGiftLibrary.remove(accountId: self.accountId, id: id)
                self.refresh()
                done(true)
            } catch {
                done(false)
                self.alert(self.tr("Не удалось удалить команду.", "Could not remove the command."))
            }
        }
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, !self.importing else { return }
        self.importing = true
        self.navigationItem.rightBarButtonItem?.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let animation = Self.readAnimation(url)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.importing = false
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                guard let animation else {
                    self.alert(self.tr("Нужен корректный векторный .tgs 512×512 до 256 КБ и до 10 секунд.", "Choose a valid 512×512 vector .tgs up to 256 KB and 10 seconds long."))
                    return
                }
                let name = String(url.deletingPathExtension().lastPathComponent.prefix(64))
                self.edit(id: nil, title: name, alias: "", animation: animation)
            }
        }
    }

    private static func readAnimation(_ url: URL) -> Data? {
        guard url.pathExtension.lowercased() == "tgs",
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1 ... CreatorCustomGiftLibrary.maxFileSize).contains(size),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count == size,
              let json = TGGUnzipData(data, 2 * 1024 * 1024),
              let document = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              document["w"] as? Int == 512, document["h"] as? Int == 512,
              let start = document["ip"] as? Double, start.isFinite, start >= 0,
              let end = document["op"] as? Double, end.isFinite,
              let frameRate = document["fr"] as? Double, (1 ... 60).contains(frameRate),
              end > start, end - start <= frameRate * 10,
              let layers = document["layers"] as? [[String: Any]], !layers.isEmpty,
              (document["assets"] as? [[String: Any]] ?? []).allSatisfy({ $0["p"] == nil && $0["u"] == nil }),
              let instance = makeLottieInstance(data: json, fitzModifier: .none, colorReplacements: nil),
              instance.frameCount > 0 else { return nil }
        return data
    }

    private func edit(id: Int64?, title: String, alias: String, animation: Data?) {
        let form = UIAlertController(title: self.tr("Команда подарка", "Gift command"), message: self.tr("Например, для winterbear команда будет gift custom winterbear.", "For winterbear, the command is gift custom winterbear."), preferredStyle: .alert)
        form.addTextField { field in
            field.placeholder = self.tr("Название подарка", "Gift name")
            field.text = title
        }
        form.addTextField { field in
            field.placeholder = "winterbear"
            field.text = alias
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.keyboardType = .asciiCapable
        }
        form.addAction(UIAlertAction(title: self.tr("Отмена", "Cancel"), style: .cancel))
        form.addAction(UIAlertAction(title: self.tr("Сохранить", "Save"), style: .default) { [weak self, weak form] _ in
            guard let self, let fields = form?.textFields else { return }
            let title = fields[0].text ?? ""
            let alias = fields[1].text ?? ""
            do {
                try CreatorCustomGiftLibrary.save(accountId: self.accountId, id: id, alias: alias, title: title, animation: animation)
                self.refresh()
            } catch {
                let message: String
                switch error {
                case CreatorCustomGiftLibrary.SaveError.duplicateCommand:
                    message = self.tr("Эта команда уже занята.", "That command is already in use.")
                case CreatorCustomGiftLibrary.SaveError.invalidName:
                    message = self.tr("Укажи название до 64 символов и команду до 32. Начни команду с латинской буквы. Можно использовать цифры, дефис и подчёркивание.", "Use a name up to 64 characters and a command up to 32. Start with a Latin letter. Digits, hyphens and underscores are allowed.")
                default:
                    message = self.tr("Не удалось сохранить подарок.", "Could not save the gift.")
                }
                self.alert(message) { [weak self] in self?.edit(id: id, title: title, alias: alias, animation: animation) }
            }
        })
        self.present(form, animated: true)
    }

    private func alert(_ message: String, completion: (() -> Void)? = nil) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion?() })
        self.present(alert, animated: true)
    }
}
