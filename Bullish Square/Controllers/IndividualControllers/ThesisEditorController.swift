//
//  ThesisEditorController.swift
//  Bullish Square
//
//  Created by Javier Gomez on 11/25/26.
//

import UIKit

///"Why are you watching it?" (BS-318). Shown as a sheet right after a stock is added, with Skip
///(Javier's decision, 23 Nov 2026), and from the Thesis card to write or edit one later.
///Skipping never undoes the add: decoration never gates navigation.
///
///The reasons and conditions are the person's own; the app states what happened against them
///and never says what to do.
final class ThesisEditorController: UIViewController {

    private enum Section: Int, CaseIterable {
        case reason, note, reconsider, exitPlan
    }

    ///The exit plan's rows (BS-320): only the goal until one is chosen. The short-term plan
    ///(BS-334) has its own target, floor and deadline instead of a month.
    private enum ExitRow {
        case goal, targetMonth, monthsBefore, why
        case targetPrice, floorPrice, deadline, deadlineDate, whyAdvance
    }

    private enum ReconsiderRow: Int, CaseIterable {
        case trendBreak, belowStart, belowHigh, business
    }

    ///Hears the saved thesis; nil when skipped or cancelled.
    var onFinish: ((Thesis?) -> Void)?

    private let ticker: String
    private let watchlistID: String
    ///Set when editing; a new thesis gets its starting close when the sheet opens.
    private var thesis: Thesis?
    private var reason: ThesisReason?
    private var note: String
    private var trendBreak: Bool
    private var belowStart: Double?
    private var belowHigh: Double?
    ///nil: no exit plan. `exitNoDate` is "Other, no date".
    private var exitGoal: ExitGoal?
    private var exitNoDate: Bool
    private var exitTargetMonth: String
    private var exitMonthsBefore: Int
    ///The short-term plan's levels, the person's own; nil when left empty.
    private var exitTargetPrice: Double?
    private var exitFloorPrice: Double?
    private var exitDeadlineOn: Bool
    ///"yyyy-MM-dd"; used only while `exitDeadlineOn`.
    private var exitDeadline: String
    ///While a price field has the keyboard, the exit section isn't reloaded under it.
    private var editingPrice = false
    ///The starting close for a new thesis, from health; nil until it answers, or if it can't.
    private var start: (date: String, price: Double?)?
    ///The last settled close, for the short-term plan's checks; nil until health answers.
    private var lastClose: (date: String, price: Double)?
    private var isNew: Bool { thesis == nil }

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private lazy var saveButton = UIBarButtonItem(title: "Save", style: .done, target: self, action: #selector(saveTapped))
    ///The choices for both price conditions: off, or this far below.
    private static let drops: [Double] = [0.10, 0.15, 0.20, 0.25, 0.30, 0.40, 0.50]

    init(ticker: String, watchlistID: String, thesis: Thesis?) {
        self.ticker = ticker.uppercased()
        self.watchlistID = watchlistID
        self.thesis = thesis
        reason = thesis?.reason
        note = thesis?.note ?? ""
        trendBreak = thesis?.reconsiderOnTrendBreak ?? true
        belowStart = thesis?.reconsiderBelowStart
        belowHigh = thesis?.reconsiderBelowHigh
        exitGoal = thesis?.exitPlan?.goal
        exitNoDate = thesis?.exitPlan != nil && thesis?.exitPlan?.targetMonth == nil
        //Two years out until the person picks a month.
        exitTargetMonth = thesis?.exitPlan?.targetMonth ?? ExitPlan.month(of: Date().addingTimeInterval(2 * 365 * 86_400))
        exitMonthsBefore = thesis?.exitPlan?.monthsBefore ?? ExitPlan.defaultMonthsBefore
        exitTargetPrice = thesis?.exitPlan?.targetPrice
        exitFloorPrice = thesis?.exitPlan?.floorPrice
        exitDeadlineOn = thesis?.exitPlan?.deadline != nil
        //Three months out until the person picks a day.
        exitDeadline = thesis?.exitPlan?.deadline ?? Self.localDay(of: Date().addingTimeInterval(91 * 86_400))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("ThesisEditorController is built in code")
    }

    ///In its own navigation controller, as a sheet.
    func embedded() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        //Swiping down is a skip, not a lost edit: nothing is half-saved.
        navigation.isModalInPresentation = false
        return navigation
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isNew ? "Why Watch \(Self.displaySymbol(ticker))?" : "Your Thesis"
        view.backgroundColor = UIColor(named: "colorPrimary")
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: isNew ? "Skip" : "Cancel", style: .plain,
                                                           target: self, action: #selector(skipTapped))
        navigationItem.rightBarButtonItem = saveButton
        saveButton.isEnabled = reason != nil

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .interactive
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        tableView.register(NoteCell.self, forCellReuseIdentifier: NoteCell.identifier)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        loadHealth()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        //A swipe down finishes the sheet like Skip, so the caller always hears once.
        if isBeingDismissed || navigationController?.isBeingDismissed == true { finish(nil) }
    }

    // MARK: - Starting point

    ///The last settled close. A new thesis starts from it, so "since you started watching"
    ///compares closes with closes; without it the thesis still saves, dated today, and the card
    ///asks the server for the close of that day. The short-term plan checks its levels against
    ///it (BS-334), and saves without the check when it can't be had.
    private func loadHealth() {
        StockAPI.shared.getStockHealth(ticker: ticker) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                if case .success(let answer) = result, let health = answer.health {
                    if self.isNew { self.start = (health.asOf, health.close) }
                    self.lastClose = (health.asOf, health.close)
                } else if self.isNew {
                    self.start = (Self.newYorkToday(), nil)
                }
                self.tableView.reloadSections(IndexSet(integer: Section.reconsider.rawValue), with: .none)
                if self.exitGoal == .shortTerm && !self.editingPrice { self.reloadExitPlan(animated: false) }
            }
        }
    }

    ///"2027-03-15" for the day a date falls on where the person is, as the date picker shows it.
    private static func localDay(of date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 1, parts.day ?? 1)
    }

    ///Noon where the person is on a "yyyy-MM-dd" day, for the date picker.
    private static func localDate(ofDay day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private static func newYorkToday() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func displaySymbol(_ ticker: String) -> String {
        ticker.hasPrefix("^") ? String(ticker.dropFirst()) : ticker
    }

    // MARK: - Actions

    private var finished = false

    ///Calls `onFinish` once, whichever way the sheet closes.
    private func finish(_ saved: Thesis?) {
        guard !finished else { return }
        finished = true
        onFinish?(saved)
    }

    @objc private func skipTapped() {
        finish(nil)
        dismiss(animated: true)
    }

    @objc private func saveTapped() {
        guard let reason else { return }
        view.endEditing(true)
        if let problem = shortTermProblem() {
            Utilities.showAlert(on: self, title: problem.title, message: problem.message)
            return
        }
        var updated: Thesis
        if let thesis {
            updated = thesis
            updated.reason = reason
        } else {
            let start = start ?? (Self.newYorkToday(), nil)
            updated = Thesis.new(ticker: ticker, watchlistID: watchlistID, reason: reason,
                                 startDate: start.date, startPrice: start.price)
        }
        updated.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.reconsiderOnTrendBreak = trendBreak
        updated.reconsiderBelowStart = belowStart
        updated.reconsiderBelowHigh = belowHigh
        updated.exitPlan = exitPlan

        saveButton.isEnabled = false
        ThesisStore.shared.save(updated) { [weak self] error in
            guard let self else { return }
            if error != nil {
                self.saveButton.isEnabled = true
                Utilities.showAlert(on: self, title: "Can't Save", message: "Check your connection and try again.")
                return
            }
            self.thesis = updated
            self.finish(updated)
            self.dismiss(animated: true)
        }
    }

    // MARK: - Exit plan

    ///What the sheet would save, from its controls.
    private var exitPlan: ExitPlan? {
        guard let exitGoal else { return nil }
        if exitGoal == .shortTerm {
            return ExitPlan(goal: .shortTerm, targetMonth: nil, monthsBefore: ExitPlan.defaultMonthsBefore,
                            targetPrice: exitTargetPrice, floorPrice: exitFloorPrice,
                            deadline: exitDeadlineOn ? exitDeadline : nil)
        }
        return ExitPlan(goal: exitGoal, targetMonth: exitNoDate ? nil : exitTargetMonth, monthsBefore: exitMonthsBefore)
    }

    private var exitRows: [ExitRow] {
        guard let exitGoal else { return [.goal, .why] }
        //Nothing to sell gradually toward, so no "Why sell gradually?" either.
        if exitGoal == .longTerm { return [.goal] }
        if exitGoal == .shortTerm {
            return [.goal, .targetPrice, .floorPrice, .deadline] + (exitDeadlineOn ? [.deadlineDate] : []) + [.whyAdvance]
        }
        return exitNoDate ? [.goal, .why] : [.goal, .targetMonth, .monthsBefore, .why]
    }

    private func reloadExitPlan(animated: Bool = true) {
        tableView.reloadSections(IndexSet(integer: Section.exitPlan.rawValue), with: animated ? .automatic : .none)
    }

    ///Why the short-term plan can't be saved as it is; nil when it can, or isn't chosen. A level
    ///the close has already passed would ask right away, so a new or moved one is checked
    ///against the last close; one kept from before is left alone even if the price reached it.
    private func shortTermProblem() -> (title: String, message: String)? {
        guard exitGoal == .shortTerm else { return nil }
        if exitTargetPrice == nil && exitFloorPrice == nil && !exitDeadlineOn {
            return ("Nothing to Check", "A short-term plan needs a target price, a floor price or a deadline.")
        }
        if let target = exitTargetPrice, let floor = exitFloorPrice, target <= floor {
            return ("Check the Prices", "The target needs to be above the floor.")
        }
        let saved = thesis?.exitPlan?.goal == .shortTerm ? thesis?.exitPlan : nil
        if let close = lastClose?.price, close > 0 {
            if let target = exitTargetPrice, target != saved?.targetPrice, target <= close {
                return ("Check the Target", "The last close was \(Self.priceText(close)), already at or above \(Self.priceText(target)). "
                        + "The target is checked against closes from now on, so it needs to be above the last close.")
            }
            if let floor = exitFloorPrice, floor != saved?.floorPrice, floor >= close {
                return ("Check the Floor", "The last close was \(Self.priceText(close)), already at or below \(Self.priceText(floor)). "
                        + "The floor is checked against closes from now on, so it needs to be below the last close.")
            }
        }
        return nil
    }

    ///A price field for the target or floor: the person types their own number, the app never
    ///fills one in. Empty is no level.
    private func priceField(value: Double?, label: String, set: @escaping (Double?) -> Void) -> UITextField {
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 120, height: 34))
        field.borderStyle = .roundedRect
        field.keyboardType = .decimalPad
        field.textAlignment = .right
        field.placeholder = "None"
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.accessibilityLabel = label
        field.text = value.map { Self.decimalFormatter.string(from: NSNumber(value: $0)) ?? "" }
        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        toolbar.items = [UIBarButtonItem(systemItem: .flexibleSpace),
                         UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.view.endEditing(true) })]
        toolbar.sizeToFit()
        field.inputAccessoryView = toolbar
        field.addAction(UIAction { [weak self] _ in self?.editingPrice = true }, for: .editingDidBegin)
        field.addAction(UIAction { action in
            let text = (action.sender as? UITextField)?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            set((Self.decimalFormatter.number(from: text)?.doubleValue).flatMap { $0 > 0 ? $0 : nil })
        }, for: .editingChanged)
        //Reloaded on the next turn, so moving straight to the other price field keeps the keyboard.
        field.addAction(UIAction { [weak self] _ in
            self?.editingPrice = false
            DispatchQueue.main.async {
                guard let self, !self.editingPrice else { return }
                self.reloadExitPlan(animated: false)
            }
        }, for: .editingDidEnd)
        return field
    }

    ///The person's own decimal separator, both ways.
    private static let decimalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 4
        return formatter
    }()

    ///"12% above the last close", or nothing until health answers.
    private func distanceText(to level: Double?) -> String? {
        guard let level, let close = lastClose?.price, close > 0 else { return nil }
        let change = level / close - 1
        if abs(change) < 0.0005 { return "At the last close" }
        return "\(StockHealthFormat.unsignedPercent(abs(change), digits: 0)) \(change > 0 ? "above" : "below") the last close"
    }

    ///The deadline's day; tomorrow at the earliest, since today's close may already be in.
    private func deadlinePicker() -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        picker.minimumDate = Date().addingTimeInterval(86_400)
        picker.date = Self.localDate(ofDay: exitDeadline) ?? Date().addingTimeInterval(91 * 86_400)
        picker.addAction(UIAction { [weak self] action in
            guard let picker = action.sender as? UIDatePicker else { return }
            self?.exitDeadline = Self.localDay(of: picker.date)
        }, for: .valueChanged)
        return picker
    }

    ///None, Long term, the four goals, and "Other, no date".
    private func goalButton() -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .capsule
        configuration.title = exitGoal.map { exitNoDate ? "\($0.title), no date" : $0.title } ?? "None"
        button.configuration = configuration
        let choose: (ExitGoal?, Bool, String) -> UIAction = { goal, noDate, title in
            UIAction(title: title, image: goal.map { UIImage(systemName: $0.symbolName) } ?? nil,
                     state: goal == self.exitGoal && noDate == self.exitNoDate ? .on : .off) { [weak self] _ in
                self?.exitGoal = goal
                self?.exitNoDate = noDate
                self?.reloadExitPlan()
            }
        }
        button.menu = UIMenu(children: [choose(nil, false, "None")]
                             + ExitGoal.allCases.map { choose($0, false, $0.title) }
                             + [choose(.other, true, "Other, no date")])
        button.showsMenuAsPrimaryAction = true
        button.sizeToFit()
        return button
    }

    private func monthsBeforeButton() -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .capsule
        configuration.title = "\(exitMonthsBefore) months"
        button.configuration = configuration
        button.menu = UIMenu(children: ExitPlan.monthsBeforeChoices.map { months in
            UIAction(title: "\(months) months before", state: months == exitMonthsBefore ? .on : .off) { [weak self] _ in
                self?.exitMonthsBefore = months
                self?.reloadExitPlan()
            }
        })
        button.showsMenuAsPrimaryAction = true
        button.sizeToFit()
        return button
    }

    ///A month is what counts; the picker's day is ignored.
    private func monthPicker() -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        picker.minimumDate = Date()
        picker.date = ExitPlan.date(ofMonth: exitTargetMonth) ?? Date()
        picker.addAction(UIAction { [weak self] action in
            guard let picker = action.sender as? UIDatePicker else { return }
            self?.exitTargetMonth = ExitPlan.month(of: picker.date)
            self?.tableView.reloadSections(IndexSet(integer: Section.exitPlan.rawValue), with: .none)
        }, for: .valueChanged)
        return picker
    }

    ///A pull-down for one price condition: off, or one of `drops`.
    private func dropButton(current: Double?, set: @escaping (Double?) -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.gray()
        configuration.title = current.map { StockHealthFormat.unsignedPercent($0, digits: 0) } ?? "Off"
        configuration.cornerStyle = .capsule
        button.configuration = configuration
        let choose: (Double?) -> UIAction = { value in
            UIAction(title: value.map { StockHealthFormat.unsignedPercent($0, digits: 0) + " below" } ?? "Off",
                     state: value == current ? .on : .off) { [weak self] _ in
                set(value)
                self?.tableView.reloadSections(IndexSet(integer: Section.reconsider.rawValue), with: .none)
            }
        }
        button.menu = UIMenu(children: [choose(nil)] + Self.drops.map { choose($0) })
        button.showsMenuAsPrimaryAction = true
        button.sizeToFit()
        return button
    }
}

// MARK: - Table

extension ThesisEditorController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .reason: return ThesisReason.allCases.count
        case .note: return 1
        case .reconsider: return ReconsiderRow.allCases.count
        case .exitPlan: return exitRows.count
        }
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .reason: return "Why are you watching \(Self.displaySymbol(ticker))?"
        case .note: return "In your own words (optional)"
        case .reconsider: return "What would make you look again?"
        case .exitPlan: return "Exit plan (optional)"
        }
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if Section(rawValue: section) == .exitPlan {
            guard let plan = exitPlan else {
                return "If this money is for something, pick it and when. The app reminds you to sell gradually; it never sells anything."
            }
            switch plan.phase() {
            case .longTerm:
                let day = thesis?.startDate ?? start?.date
                //"13 Nov": the day of the year the thesis started.
                let when = day.map { " on \(StockHealthFormat.day($0).split(separator: " ").prefix(2).joined(separator: " "))" } ?? ""
                return "No date to sell and no selling reminders. Once a year\(when), the app asks whether your reason still holds. "
                    + "What would make you look again keeps working."
            case .shortTerm:
                let close = lastClose.map { " Last close \(Self.priceText($0.price)) on \(StockHealthFormat.day($0.date))." } ?? ""
                return "Your own numbers, picked now. After each close the app checks them; when one is reached, or the "
                    + "deadline comes first, it asks whether your reason still holds. It never suggests the numbers and "
                    + "never sells anything.\(close)"
            case .noDate: return "No date, so no reminders."
            case .before: return "\(plan.countdown). A reminder twice a year until then, then each month while you sell."
            case .selling, .past: return "\(plan.countdown)."
            }
        }
        guard Section(rawValue: section) == .reconsider else { return nil }
        var lines: [String] = []
        if let thesis {
            lines.append("Started watching on \(StockHealthFormat.day(thesis.startDate)).")
        } else if let start {
            let price = start.price.map { " at \(Self.priceText($0))" } ?? ""
            lines.append("Starts from the \(StockHealthFormat.day(start.date)) close\(price).")
        }
        lines.append("Private to your account. The app shows what happened against these, never what to do.")
        return lines.joined(separator: " ")
    }

    private static func priceText(_ value: Double) -> String {
        String(format: value < 1 ? "$%.4f" : "$%.2f", value)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {
        case .reason:
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            let option = ThesisReason.allCases[indexPath.row]
            var content = cell.defaultContentConfiguration()
            content.text = option.title
            content.image = UIImage(systemName: option.symbolName)
            cell.contentConfiguration = content
            cell.accessoryView = nil
            cell.accessoryType = option == reason ? .checkmark : .none
            cell.selectionStyle = .default
            cell.accessibilityTraits = option == reason ? [.button, .selected] : .button
            return cell

        case .note:
            let cell = tableView.dequeueReusableCell(withIdentifier: NoteCell.identifier, for: indexPath) as! NoteCell
            cell.configure(text: note) { [weak self] text in self?.note = text }
            return cell

        case .reconsider:
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            var content = UIListContentConfiguration.subtitleCell()
            content.secondaryTextProperties.color = .secondaryLabel
            content.secondaryTextProperties.numberOfLines = 0
            content.textProperties.numberOfLines = 0
            cell.accessoryType = .none
            cell.selectionStyle = .none
            switch ReconsiderRow(rawValue: indexPath.row)! {
            case .trendBreak:
                content.text = "Trend break"
                content.secondaryText = "Two closes more than 2% under its 200-day average"
                let toggle = UISwitch()
                toggle.isOn = trendBreak
                toggle.addAction(UIAction { [weak self] action in
                    self?.trendBreak = (action.sender as? UISwitch)?.isOn ?? false
                }, for: .valueChanged)
                cell.accessoryView = toggle
            case .belowStart:
                content.text = "Below my starting price"
                content.secondaryText = belowStart.map { "When it closes \(StockHealthFormat.unsignedPercent($0, digits: 0)) under where you started" } ?? "Off"
                cell.accessoryView = dropButton(current: belowStart) { [weak self] in self?.belowStart = $0 }
            case .belowHigh:
                content.text = "Below its high since I started"
                content.secondaryText = belowHigh.map { "When it closes \(StockHealthFormat.unsignedPercent($0, digits: 0)) under the highest close since" } ?? "Off"
                cell.accessoryView = dropButton(current: belowHigh) { [weak self] in self?.belowHigh = $0 }
            case .business:
                content.text = "Business conditions"
                content.secondaryText = "Revenue growth, margins, debt. Needs data the app doesn't have yet."
                content.textProperties.color = .secondaryLabel
                let label = UILabel()
                label.text = "Needs data"
                label.font = UIFont.preferredFont(forTextStyle: .footnote)
                label.textColor = .tertiaryLabel
                label.sizeToFit()
                cell.accessoryView = label
            }
            cell.contentConfiguration = content
            return cell

        case .exitPlan:
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            var content = cell.defaultContentConfiguration()
            cell.accessoryType = .none
            cell.selectionStyle = .none
            cell.accessoryView = nil
            switch exitRows[indexPath.row] {
            case .goal:
                content.text = "Goal"
                content.image = UIImage(systemName: exitGoal?.symbolName ?? "flag")
                cell.accessoryView = goalButton()
            case .targetMonth:
                content.text = "Target month"
                cell.accessoryView = monthPicker()
            case .monthsBefore:
                content.text = "Start selling gradually"
                content.secondaryText = ExitPlan(goal: exitGoal ?? .other, targetMonth: exitTargetMonth,
                                                 monthsBefore: exitMonthsBefore).startText.map { "From \($0)" }
                cell.accessoryView = monthsBeforeButton()
            case .why:
                content.text = "Why sell gradually?"
                content.textProperties.color = .tintColor
                content.image = UIImage(systemName: "info.circle")
                cell.selectionStyle = .default
            case .targetPrice:
                content = UIListContentConfiguration.subtitleCell()
                content.text = "Target price"
                content.secondaryText = distanceText(to: exitTargetPrice) ?? "A close at or above it"
                content.secondaryTextProperties.color = .secondaryLabel
                content.image = UIImage(systemName: "arrow.up.to.line")
                cell.accessoryView = priceField(value: exitTargetPrice, label: "Target price") { [weak self] in self?.exitTargetPrice = $0 }
            case .floorPrice:
                content = UIListContentConfiguration.subtitleCell()
                content.text = "Floor price"
                content.secondaryText = distanceText(to: exitFloorPrice) ?? "A close at or below it"
                content.secondaryTextProperties.color = .secondaryLabel
                content.image = UIImage(systemName: "arrow.down.to.line")
                cell.accessoryView = priceField(value: exitFloorPrice, label: "Floor price") { [weak self] in self?.exitFloorPrice = $0 }
            case .deadline:
                content = UIListContentConfiguration.subtitleCell()
                content.text = "Deadline"
                content.secondaryText = "The day to look again if neither price has come"
                content.secondaryTextProperties.color = .secondaryLabel
                content.secondaryTextProperties.numberOfLines = 0
                content.image = UIImage(systemName: "calendar")
                let toggle = UISwitch()
                toggle.isOn = exitDeadlineOn
                toggle.accessibilityLabel = "Deadline"
                toggle.addAction(UIAction { [weak self] action in
                    self?.exitDeadlineOn = (action.sender as? UISwitch)?.isOn ?? false
                    self?.reloadExitPlan()
                }, for: .valueChanged)
                cell.accessoryView = toggle
            case .deadlineDate:
                content.text = "Day"
                cell.accessoryView = deadlinePicker()
            case .whyAdvance:
                content.text = "Why decide in advance?"
                content.textProperties.color = .tintColor
                content.image = UIImage(systemName: "info.circle")
                cell.selectionStyle = .default
            }
            cell.contentConfiguration = content
            return cell
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if Section(rawValue: indexPath.section) == .exitPlan, indexPath.row < exitRows.count, exitRows[indexPath.row] == .why {
            present(GradualExitController().embedded(), animated: true)
            return
        }
        if Section(rawValue: indexPath.section) == .exitPlan, indexPath.row < exitRows.count, exitRows[indexPath.row] == .whyAdvance {
            present(PlanAheadController().embedded(), animated: true)
            return
        }
        guard Section(rawValue: indexPath.section) == .reason,
              indexPath.row < ThesisReason.allCases.count else { return }
        reason = ThesisReason.allCases[indexPath.row]
        saveButton.isEnabled = true
        tableView.reloadSections(IndexSet(integer: Section.reason.rawValue), with: .none)
    }
}

// MARK: - Note cell

///A few lines of the person's own words, with a placeholder and the length limit.
private final class NoteCell: UITableViewCell, UITextViewDelegate {

    static let identifier = "NoteCell"
    private let textView = UITextView()
    private let placeholder = UILabel()
    private var onChange: ((String) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        textView.font = UIFont.preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        textView.accessibilityLabel = "In your own words"
        textView.translatesAutoresizingMaskIntoConstraints = false
        placeholder.text = "AI data-centre demand, a new product, the dividend…"
        placeholder.font = textView.font
        placeholder.textColor = .tertiaryLabel
        placeholder.numberOfLines = 0
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(textView)
        contentView.addSubview(placeholder)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: margins.topAnchor),
            textView.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            textView.heightAnchor.constraint(greaterThanOrEqualToConstant: 66),
            placeholder.topAnchor.constraint(equalTo: margins.topAnchor),
            placeholder.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            placeholder.trailingAnchor.constraint(equalTo: margins.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("NoteCell is built in code")
    }

    func configure(text: String, onChange: @escaping (String) -> Void) {
        textView.text = text
        placeholder.isHidden = !text.isEmpty
        self.onChange = onChange
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let current = textView.text as NSString
        return current.replacingCharacters(in: range, with: text).count <= Thesis.noteLimit
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        onChange?(textView.text)
        //Grows with the text: the table re-measures the row without a reload.
        if let table = superview as? UITableView ?? superview?.superview as? UITableView {
            UIView.performWithoutAnimation {
                table.beginUpdates()
                table.endUpdates()
            }
        }
    }
}
