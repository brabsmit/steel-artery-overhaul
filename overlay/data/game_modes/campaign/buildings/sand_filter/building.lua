return {
    id = 'sand_filter',
    category = 'maintenance',
    category_order = 11,
    type = 'base',
    research_required = 'sand_filtration',
    costs = {planks = 30, iron_parts = 10},
    points = {manual = 8, intellectual = 6},
    w = 2,
    h = 3,
    work = {
        salary = 7,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 1,
    },
    custom_storage = {water = 1000, dirty_water = 1000},
    production = {
        {
            key = 'water',
            icon = 'water',
            points = {time = 500},
            costs = {dirty_water = 100},
            products = {water = 50},
        },
    },
}
