return {
    id = 'charcoal_kiln',
    category = 'production',
    category_order = 2,
    type = 'base',
    research_required = 'charcoal',
    costs = {iron_plates = 12, iron_parts = 14, ceramic = 20, clay = 20},
    points = {manual = 24, intellectual = 16},
    w = 3,
    h = 3,
    work = {
        salary = 9,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 1,
    },
    production = {
        {
            key = 'coal',
            icon = 'coal',
            points = {time = 180},
            costs = {logs = 40},
            products = {coal = 25},
        },
    },
}
