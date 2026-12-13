import CloudKit
import CoreData
import Foundation

/// One managed object per domain record. References use the stable identifiers from
/// backlog buddy exports so imports and CloudKit deliveries can arrive in any order.
enum BoardModel {
    static let containerID = "iCloud.com.owlmedia.backlogbuddy"
    static let sharedEntities = ["project", "lane", "label", "module", "cycle", "task", "pin", "task_change"]
    static func entityName(_ table: String) -> String {
        "OB" + table.split(separator: "_").map { $0.capitalized }.joined()
    }

    nonisolated(unsafe) static let model: NSManagedObjectModel = {
        let model = NSManagedObjectModel()
        func entity(_ name: String, _ strings: String, _ numbers: String = "", arrays: String = "")
            -> NSEntityDescription
        {
            let entity = NSEntityDescription()
            entity.name = entityName(name)
            entity.managedObjectClassName = "NSManagedObject"
            func properties(_ keys: String, _ type: NSAttributeType) -> [NSAttributeDescription] {
                keys.split(separator: " ").map { key in
                    let field = NSAttributeDescription()
                    field.name = "v_" + key
                    field.attributeType = type
                    field.isOptional = true
                    return field
                }
            }
            var fields = properties("id " + strings, .stringAttributeType)
            fields += properties(numbers, .integer64AttributeType)
            fields += properties(arrays, .binaryDataAttributeType)
            if name == "project" { fields += properties("archived", .booleanAttributeType) }
            entity.properties = fields
            entity.indexes = fields.filter {
                ["v_id", "v_project_id", "v_task_id", "v_lane_id"].contains($0.name)
            }.map {
                NSFetchIndexDescription(
                    name: "idx_" + name + "_" + $0.name,
                    elements: [NSFetchIndexElementDescription(property: $0, collationType: .binary)])
            }
            return entity
        }
        let synced = [
            entity(
                "project", "name notes key icon color theme_mode",
                "sort_order created_at theme_intensity theme_grain next_number", arrays: "theme_colors"),
            entity("lane", "project_id name status", "sort_order"),
            entity("label", "project_id name color", "sort_order"),
            entity("module", "project_id name description", "sort_order"),
            entity("cycle", "project_id name start_date end_date", "sort_order"),
            entity(
                "task",
                "project_id lane_id title notes status priority due_date commit_id commit_date kind cycle_id module_id agent agent_session",
                "number sort_order created_at completed_at archived_at", arrays: "label_ids"),
            entity("pin", "project_id kind item_id", "sort_order"),
            entity("task_change", "task_id field old_value new_value", "at seq"),
        ]
        let local = [entity("repository", "path")]
        model.entities = synced + local
        model.setEntities(synced, forConfigurationName: "Board")
        model.setEntities(local, forConfigurationName: "Device")
        return model
    }()
}

final class PersistenceController: @unchecked Sendable {
    let container: NSPersistentCloudKitContainer
    let cloudEnabled: Bool
    let context: NSManagedObjectContext
    let directory: URL?
    var loadWarning: String?

    init(directory: URL?, cloud: Bool) throws {
        self.directory = directory
        cloudEnabled = cloud && directory != nil
        let container = NSPersistentCloudKitContainer(name: "backlog buddy", managedObjectModel: BoardModel.model)
        self.container = container
        var descriptions: [NSPersistentStoreDescription] = []
        for configuration in ["Board", "Device"] {
            let description = NSPersistentStoreDescription()
            description.configuration = configuration
            description.shouldAddStoreAsynchronously = false
            description.cloudKitContainerOptions = nil
            if let directory {
                description.url = directory.appending(path: configuration + ".sqlite")
                description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
                description.setOption(
                    true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
                if configuration == "Board" && cloudEnabled {
                    let options = NSPersistentCloudKitContainerOptions(containerIdentifier: BoardModel.containerID)
                    options.databaseScope = .private
                    description.cloudKitContainerOptions = options
                }
            } else {
                description.type = NSInMemoryStoreType
                description.url = URL(fileURLWithPath: "/dev/null/" + configuration)
            }
            descriptions.append(description)
        }
        container.persistentStoreDescriptions = descriptions
        var failure: Error?
        container.loadPersistentStores { _, error in if let error { failure = error } }
        if let failure { throw failure }
        context = container.newBackgroundContext()
        context.transactionAuthor = "backlog buddy"
        context.undoManager = nil
    }

    func close() throws {
        context.performAndWait { context.reset() }
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }
}
