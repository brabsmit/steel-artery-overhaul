return {
    id = 'rail_amphitheater',
    category = 'service',
    category_order = 10,
    type = 'base',
    research_required = 'circus',
    components = {service_user_work_render = true},
    costs = {iron_plates = 90, iron_parts = 80, planks = 120, fabrics = 60, furniture = 40},
    points = {manual = 160, intellectual = 100, creative = 180},
    w = 6,
    h = 4,
    work = {
        salary = 12,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    service = {
        price = 35,
        duration = 25,
        benefits = {happiness = 85},
        max_users = 12,
    },
}
