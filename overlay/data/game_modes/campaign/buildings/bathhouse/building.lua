return {
    id = 'bathhouse',
    category = 'service',
    category_order = 6,
    type = 'base',
    research_required = 'bath',
    components = {dirt_cleaning_service = true},
    costs = {iron_plates = 24, iron_parts = 16, copper_parts = 10, ceramic = 20, glass = 10},
    points = {manual = 30, intellectual = 30, creative = 20},
    w = 4,
    h = 3,
    work = {
        salary = 11,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 1,
    },
    service = {
        price = 32,
        duration = 20,
        benefits = {hygiene = 100, happiness = 25, toilet = 15},
        costs = {water = 15, coal = 2},
        products = {dirty_water = 14},
        max_users = 4,
    },
}
