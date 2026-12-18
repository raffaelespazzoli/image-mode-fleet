db.createUser(
    {
        user: "superfight",
        pwd: "superfight",
        roles: [
            { role: "readWrite", db: "fights" }
        ]
    }
)

// Allow host otelcol mongodbreceiver to run $indexStats on admin.system.* without
// logging Unauthorized partial-scrape errors every collection_interval.
const adminDb = db.getSiblingDB("admin");
adminDb.createRole({
    role: "otelIndexStats",
    privileges: [
        { resource: { db: "admin", collection: "system.version" }, actions: ["indexStats"] },
        { resource: { db: "admin", collection: "system.users" }, actions: ["indexStats"] }
    ],
    roles: []
});
adminDb.grantRolesToUser("super", [{ role: "otelIndexStats", db: "admin" }]);
