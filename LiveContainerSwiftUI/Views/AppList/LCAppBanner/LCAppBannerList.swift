import Combine
import UIKit

final class LCAppBannerList: NSObject, UITableViewDataSource, UITableViewDelegate {
    weak var controller: LCAppListViewController?
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var visibleApps: [LCAppModel] = []
    private var hiddenApps: [LCAppModel]?
    private var skeletonCount = 0
    private var footer = ""
    private var darkIcon = false
    private var dynamicColors = true

    override init() {
        super.init()
        tableView.backgroundColor = .systemBackground
        tableView.separatorStyle = .none
        tableView.rowHeight = 96
        tableView.estimatedRowHeight = 96
        tableView.alwaysBounceVertical = true
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(LCAppBannerTableCell.self, forCellReuseIdentifier: "banner")
        tableView.register(LCAppBannerSkeletonCell.self, forCellReuseIdentifier: "skeleton")
        tableView.register(LCAppBannerFooterView.self, forHeaderFooterViewReuseIdentifier: "footer")
        tableView.register(LCAppBannerSectionHeaderView.self, forHeaderFooterViewReuseIdentifier: "header")
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
    }

    var scrollView: UITableView { tableView }

    func display(_ apps: [LCAppModel], hidden: [LCAppModel]?, skeletonCount: Int, footer: String,
                 darkIcon: Bool, dynamicColors: Bool) {
        visibleApps = apps
        hiddenApps = hidden
        self.skeletonCount = skeletonCount
        self.footer = footer
        self.darkIcon = darkIcon
        self.dynamicColors = dynamicColors
        tableView.reloadData()
    }

    private func model(at indexPath: IndexPath) -> LCAppModel? {
        if indexPath.section == 0 {
            return visibleApps.indices.contains(indexPath.row) ? visibleApps[indexPath.row] : nil
        }
        guard let hiddenApps, hiddenApps.indices.contains(indexPath.row) else { return nil }
        return hiddenApps[indexPath.row]
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        hiddenApps == nil ? 1 : 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 {
            return visibleApps.count
        }
        if skeletonCount > 0 {
            return skeletonCount
        }
        return hiddenApps?.count ?? 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 1, skeletonCount > 0 {
            return tableView.dequeueReusableCell(withIdentifier: "skeleton", for: indexPath)
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "banner", for: indexPath) as! LCAppBannerTableCell
        if let model = model(at: indexPath) {
            cell.configure(model: model, darkIcon: darkIcon, dynamicColors: dynamicColors, controller: controller)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        if indexPath.section == 1, skeletonCount > 0 {
            controller?.unlockHiddenApps()
        }
    }

    func tableView(_ tableView: UITableView,
                   contextMenuConfigurationForRowAt indexPath: IndexPath,
                   point: CGPoint) -> UIContextMenuConfiguration? {
        guard !(indexPath.section == 1 && skeletonCount > 0), let model = model(at: indexPath),
              !model.isAppRunning, !model.isSigningInProgress else { return nil }
        return UIContextMenuConfiguration(identifier: indexPath as NSIndexPath, previewProvider: nil) { [weak self] _ in
            self?.controller?.menu(for: model)
        }
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard section == 1 else { return nil }
        let header = tableView.dequeueReusableHeaderFooterView(withIdentifier: "header") as! LCAppBannerSectionHeaderView
        header.configure("lc.appList.hiddenApps".loc)
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 1 ? 44 : 0
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard section == numberOfSections(in: tableView) - 1 else { return nil }
        let footer = tableView.dequeueReusableHeaderFooterView(withIdentifier: "footer") as! LCAppBannerFooterView
        footer.configure(self.footer)
        footer.onTripleTap = { [weak self] in self?.controller?.unlockHiddenApps() }
        return footer
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        guard section == numberOfSections(in: tableView) - 1 else { return 0 }
        let width = max(1, tableView.bounds.width - 32)
        let size = (footer as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: UIFont.preferredFont(forTextStyle: .body)],
            context: nil
        )
        return ceil(size.height) + 40
    }
}

private final class LCAppBannerTableCell: UITableViewCell {
    private let bannerView = LCAppBannerRootView()
    private weak var controller: LCAppListViewController?
    private weak var model: LCAppModel?
    private var darkIcon = false
    private var dynamicColors = true
    private var observation: AnyCancellable?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        bannerView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bannerView)
        NSLayoutConstraint.activate([
            bannerView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            bannerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            bannerView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            bannerView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4)
        ])
        bannerView.runControl.addTarget(self, action: #selector(runTapped), for: .touchUpInside)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(bannerDoubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        bannerView.addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        observation = nil
        model = nil
        controller = nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection == nil || traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            refresh()
        }
    }

    func configure(model: LCAppModel, darkIcon: Bool, dynamicColors: Bool, controller: LCAppListViewController?) {
        self.model = model
        self.darkIcon = darkIcon
        self.dynamicColors = dynamicColors
        self.controller = controller
        observation = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refresh()
            }
        refresh()
    }

    private func refresh() {
        guard let model else { return }
        bannerView.update(
            model: model,
            appInfo: model.appInfo,
            dynamicColors: dynamicColors,
            darkModeIcon: darkIcon,
            traitCollection: traitCollection
        )
    }

    @objc private func runTapped() {
        guard let model else { return }
        controller?.launch(model)
    }

    @objc private func bannerDoubleTapped(_ gestureRecognizer: UITapGestureRecognizer) {
        let location = gestureRecognizer.location(in: bannerView)
        guard !bannerView.runControl.frame.contains(location), let model else { return }
        controller?.openSettings(model)
    }
}

private final class LCAppBannerSkeletonCell: UITableViewCell {
    private let background = UIView()
    private let icon = UIView()
    private let title = UIView()
    private let version = UIView()
    private let remark = UIView()
    private let button = UIView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "lc.appList.hiddenApps".loc
        accessibilityValue = "lc.appList.locked".loc

        background.layer.cornerRadius = 22
        background.layer.cornerCurve = .continuous
        background.backgroundColor = .secondarySystemBackground
        contentView.addSubview(background)
        background.addSubview(icon)
        background.addSubview(title)
        background.addSubview(version)
        background.addSubview(remark)
        background.addSubview(button)
        icon.backgroundColor = .systemGray4
        title.backgroundColor = .systemGray4
        version.backgroundColor = .systemGray5
        remark.backgroundColor = .systemGray5
        button.backgroundColor = .systemGray4
        for view in [icon, title, version, remark, button] {
            view.layer.cornerRadius = 4
        }
        icon.layer.cornerRadius = 16
        button.layer.cornerRadius = 16
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let frame = contentView.bounds.insetBy(dx: 16, dy: 4)
        background.frame = frame
        icon.frame = CGRect(x: frame.minX + 14, y: frame.midY - 30, width: 60, height: 60)
        title.frame = CGRect(x: icon.frame.maxX + 10, y: frame.midY - 24, width: 110, height: 16)
        version.frame = CGRect(x: icon.frame.maxX + 10, y: frame.midY - 3, width: 160, height: 12)
        remark.frame = CGRect(x: icon.frame.maxX + 10, y: frame.midY + 14, width: 120, height: 8)
        button.frame = CGRect(x: frame.maxX - 84, y: frame.midY - 16, width: 70, height: 32)
    }
}

private final class LCAppBannerSectionHeaderView: UITableViewHeaderFooterView {
    private let label = UILabel()

    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .preferredFont(forTextStyle: .title2)
        label.adjustsFontForContentSizeCategory = true
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ text: String) {
        label.text = text
        label.accessibilityTraits = .header
    }
}

private final class LCAppBannerFooterView: UITableViewHeaderFooterView {
    private let label = UILabel()
    var onTripleTap: (() -> Void)?

    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
        ])
        let tripleTap = UITapGestureRecognizer(target: self, action: #selector(tripleTapped))
        tripleTap.numberOfTapsRequired = 3
        contentView.addGestureRecognizer(tripleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ text: String) {
        label.text = text
    }

    @objc private func tripleTapped() {
        onTripleTap?()
    }
}

enum LCAppListViewModeIcon {
    static func image(for mode: LCAppListViewMode) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
        let image = renderer.image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            switch mode {
            case .grid:
                for row in 0..<3 {
                    let y = 5 + CGFloat(row) * 7
                    cg.fillEllipse(in: CGRect(x: 3, y: y - 1.5, width: 3, height: 3))
                    cg.addPath(UIBezierPath(roundedRect: CGRect(x: 9, y: y - 1.5, width: 12, height: 3),
                                            cornerRadius: 1.5).cgPath)
                    cg.fillPath()
                }
            case .list:
                let cells = [
                    CGRect(x: 3, y: 3, width: 8, height: 8),
                    CGRect(x: 13, y: 3, width: 8, height: 8),
                    CGRect(x: 3, y: 13, width: 8, height: 8),
                    CGRect(x: 13, y: 13, width: 8, height: 8)
                ]
                for rect in cells {
                    cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 2).cgPath)
                    cg.fillPath()
                }
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}
