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
        let command = "gift custom \(gift.alias)"
        if let appearance = gift.appearance {
            cell.detailTextLabel?.text = "NFT #\(appearance.number) \u{00B7} \(command)"
        } else {
            let type = self.tr("Обычный", "Regular")
            cell.detailTextLabel?.text = "\(type) \u{00B7} \(command)"
        }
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

    override func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let command = "gift custom \(self.gifts[indexPath.row].alias)"
        let action = UIContextualAction(style: .normal, title: self.tr("Скопировать команду", "Copy command")) { _, _, done in
            UIPasteboard.general.string = command
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [action])
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, !self.importing else { return }
        self.importing = true
        self.navigationItem.rightBarButtonItem?.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let result = Self.readAnimation(url)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.importing = false
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                switch result {
                case let .success(animation):
                    let name = String(url.deletingPathExtension().lastPathComponent.prefix(64))
                    self.edit(id: nil, title: name, alias: "", animation: animation)
                case let .failure(error):
                    self.alert(self.importErrorMessage(error))
                }
            }
        }
    }

    private enum ImportError: Error {
        case unreadable, fileTooLarge, invalidArchive, invalidDocument
        case invalidDimensions, invalidTiming, rasterAssets, rendererRejected
    }

    private func importErrorMessage(_ error: ImportError) -> String {
        switch error {
        case .unreadable: return self.tr("Не удалось прочитать файл. Сохраните его в «Файлы» и выберите снова.", "Could not read the file. Save it to Files and try again.")
        case .fileTooLarge: return self.tr("Файл TGS превышает 256 КБ.", "The TGS file exceeds 256 KB.")
        case .invalidArchive: return self.tr("Не удалось распаковать TGS. Архив повреждён или данные после распаковки превышают 8 МБ.", "Could not unpack the TGS. The archive is damaged or exceeds 8 MB when unpacked.")
        case .invalidDocument: return self.tr("В файле нет корректной анимации Lottie.", "The file does not contain a valid Lottie animation.")
        case .invalidDimensions: return self.tr("Нужен холст 512×512.", "The animation must use a 512×512 canvas.")
        case .invalidTiming: return self.tr("Нужна анимация до 9 секунд с частотой от 1 до 60 FPS.", "The animation must be up to 9 seconds long and use 1 to 60 FPS.")
        case .rasterAssets: return self.tr("TGS должен быть векторным. В файле есть растровые изображения.", "The TGS must be vector-only. It contains raster images.")
        case .rendererRejected: return self.tr("Этот TGS не открывается в движке анимаций Swiftgram.", "Swiftgram’s animation renderer could not open this TGS.")
        }
    }

    private static func readAnimation(_ url: URL) -> Result<Data, ImportError> {
        let data: Data
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            data = try file.read(upToCount: CreatorCustomGiftLibrary.maxFileSize + 1) ?? Data()
        } catch {
            return .failure(.unreadable)
        }
        guard data.count <= CreatorCustomGiftLibrary.maxFileSize else { return .failure(.fileTooLarge) }
        guard let json = TGGUnzipData(data, CreatorCustomGiftLibrary.maxAnimationJSONSize),
              json.count <= Int(CreatorCustomGiftLibrary.maxAnimationJSONSize) else { return .failure(.invalidArchive) }
        guard let document = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let layers = document["layers"] as? [[String: Any]], !layers.isEmpty else { return .failure(.invalidDocument) }
        guard document["w"] as? Double == 512, document["h"] as? Double == 512 else { return .failure(.invalidDimensions) }
        guard let start = document["ip"] as? Double, start.isFinite, start >= 0,
              let end = document["op"] as? Double, end.isFinite, end > start,
              let frameRate = document["fr"] as? Double, (1 ... 60).contains(frameRate),
              end - start <= frameRate * 9 else { return .failure(.invalidTiming) }
        let assets = document["assets"] as? [[String: Any]] ?? []
        guard assets.allSatisfy({ $0["p"] == nil }) else { return .failure(.rasterAssets) }
        guard let instance = makeLottieInstance(data: json, fitzModifier: .none, colorReplacements: nil),
              instance.frameCount > 0 else { return .failure(.rendererRejected) }
        return .success(data)
    }

    private func edit(id: Int64?, title: String, alias: String, animation: Data?) {
        let entry = self.gifts.first { $0.id == id }
        let data = animation ?? id.flatMap { CreatorCustomGiftLibrary.asset(accountId: self.accountId, id: $0) }
        guard let data else {
            self.alert(self.tr("Не удалось открыть анимацию.", "Could not open the animation."))
            return
        }
        let editor = CreatorCustomGiftEditor(
            accountId: self.accountId, russian: self.russian, entry: entry, initialName: title,
            initialAlias: alias, animation: data, isImport: animation != nil,
            saved: { [weak self] in self?.refresh() }
        )
        self.navigationController?.pushViewController(editor, animated: true)
    }

    private func alert(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }
}
