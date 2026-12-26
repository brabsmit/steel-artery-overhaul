return {
    id = 'tax_office',
    category = 'maintenance',
    category_order = 13,
    type = 'base',
    research_required = 'taxes',
    costs = {iron_plates = 24, iron_parts = 20, planks = 30, furniture = 16, glass = 12},
    points = {manual = 30, intellectual = 40, creative = 16},
    w = 3,
    h = 3,
    work = {
        salary = 12,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 1,
    },
}
