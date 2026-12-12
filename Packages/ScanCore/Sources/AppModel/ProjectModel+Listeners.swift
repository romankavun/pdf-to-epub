/// One object that is told about every change of a project.
@MainActor
struct ProjectListener {
    /// Weak, so that following a project does not keep a review alive.
    private(set) weak var owner: AnyObject?
    /// Does nothing once ``owner`` is gone.
    let hear: @MainActor () -> Void

    init<Owner: AnyObject>(_ owner: Owner, _ hear: @escaping @MainActor (Owner) -> Void) {
        self.owner = owner
        self.hear = { [weak owner] in
            if let owner {
                hear(owner)
            }
        }
    }
}

extension ProjectModel {
    /// Calls `hear` with `owner` after every change of the corrections, undo
    /// and redo included, once everything the project derives from them is
    /// up to date and before the call that made the change returns.
    ///
    /// Any number of owners can listen. It ends when `owner` goes away, which
    /// listening does not delay as long as `hear` uses the owner it is given
    /// instead of capturing it, or with ``stopTelling(_:)``.
    func tell<Owner: AnyObject>(_ owner: Owner, _ hear: @escaping @MainActor (Owner) -> Void) {
        listeners.append(ProjectListener(owner, hear))
    }

    /// Ends what ``tell(_:_:)`` started for `owner`.
    func stopTelling(_ owner: AnyObject) {
        listeners.removeAll { $0.owner === owner }
    }

    /// Tells every listener that the project changed.
    func tellListeners() {
        listeners.removeAll { $0.owner == nil }
        for listener in listeners {
            listener.hear()
        }
    }
}
