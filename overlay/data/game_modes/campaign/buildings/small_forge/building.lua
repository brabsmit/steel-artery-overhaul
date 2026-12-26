return {
    id = 'small_forge',
    category = 'production',
    category_order = 3,
    type = 'base',
    research_required = 'forge',
    costs = {iron_plates = 8, iron_parts = 15, planks = 6, ceramic = 6},
    points = {manual = 25, intellectual = 25},
    w = 3, h = 2,
    work = {
        salary = 11,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 1,
    },
    production = {
        {
            key = 'iron_parts',
            icon = 'iron_parts',
            points = {manual = 400, intellectual = 100},
            costs = {iron_ingots = 5, water = 5, coal = 4},
            products = {iron_parts = 25, dirty_water = 2},
        },
    },
}
