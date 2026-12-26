return {
    id = 'automaton_foundry',
    category = 'production',
    category_order = 12,
    type = 'base',
    research_required = 'automatons',
    costs = {iron_plates = 80, iron_parts = 80, copper_parts = 60, gears = 80, ceramic = 40},
    points = {manual = 120, intellectual = 140, creative = 80},
    w = 4,
    h = 3,
    work = {
        salary = 14,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    production = {
        {
            key = 'clockwork_gears',
            icon = 'gears',
            points = {manual = 160, intellectual = 120},
            costs = {iron_ingots = 8, copper_parts = 6, coal = 4},
            products = {gears = 40, iron_parts = 25},
        },
        {
            key = 'clockwork_parts',
            icon = 'iron_parts',
            points = {manual = 140, intellectual = 100},
            costs = {iron_ingots = 10, coal = 4},
            products = {iron_parts = 60, iron_plates = 30},
        },
    },
}
