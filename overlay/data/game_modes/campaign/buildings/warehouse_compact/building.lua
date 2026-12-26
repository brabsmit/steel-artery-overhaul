return {
    id = 'warehouse_compact',
    category = 'maintenance',
    category_order = 1,
    type = 'base',
    -- Compact 2x2 storehouse: two resource slots of 3000 each, so a
    -- small footprint can hold two different resources. Fits in
    -- leftover chassis space where a full Warehouse I (3x4) won't.
    components = {warehouse = {slots = 2}},
    costs = {planks = 16, iron_parts = 6},
    points = {manual = 8},
    w = 2,
    h = 2,
    max_storage_resourses = 3000,
}
