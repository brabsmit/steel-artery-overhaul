return {
    id = 'dynamo_generator',
    category = 'maintenance',
    category_order = 14,
    type = 'base',
    research_required = 'electricity',
    costs = {iron_plates = 140, iron_parts = 120, copper_parts = 160, gears = 120, glass = 80, ceramic = 60},
    points = {manual = 180, intellectual = 240, creative = 120},
    w = 5,
    h = 4,
    work = {
        salary = 16,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    production = {
        {
            key = 'electrify_grid',
            icon = 'coal',
            points = {time = 360},
            costs = {coal = 15, dirty_water = 40},
            products = {water = 25},
        },
    },
}
