return {
    id = 'capsule_cabin',
    category = 'service',
    category_order = 2,
    type = 'base',
    research_required = 'capsule_cabins',
    components = {sleep_service = true},
    costs = {iron_plates = 12, iron_parts = 16, glass = 10, furniture = 6, fabrics = 4},
    points = {manual = 14, intellectual = 10},
    w = 2,
    h = 2,
    service = {
        price = 25,
        duration = 420,
        benefits = {energy = 100, happiness = 10},
        max_users = 3,
    },
}
