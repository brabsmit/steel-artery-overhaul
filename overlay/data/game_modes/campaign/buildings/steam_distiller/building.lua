return {
    id = 'steam_distiller',
    category = 'maintenance',
    category_order = 12,
    type = 'base',
    research_required = 'advanced_water_purification',
    costs = {iron_plates = 36, iron_parts = 30, copper_parts = 24, glass = 20, ceramic = 16},
    points = {manual = 32, intellectual = 44},
    w = 3,
    h = 4,
    work = {
        salary = 12,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 1,
    },
    custom_storage = {water = 1500, dirty_water = 1500, coal = 100},
    production = {
        {
            key = 'water',
            icon = 'water',
            points = {time = 180},
            costs = {dirty_water = 200, coal = 2},
            products = {water = 180},
        },
    },
}
