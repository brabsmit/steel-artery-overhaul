return {
    id = 'grand_observatory',
    category = 'maintenance',
    category_order = 9,
    type = 'base',
    research_required = 'observatory',
    components = {research = true},
    costs = {iron_plates = 70, iron_parts = 90, copper_parts = 60, glass = 140, furniture = 40},
    points = {manual = 160, intellectual = 180, creative = 140},
    w = 5,
    h = 5,
    work = {
        salary = 14,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 5,
    },
}
