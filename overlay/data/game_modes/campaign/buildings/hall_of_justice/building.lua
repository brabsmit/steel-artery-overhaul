return {
    id = 'hall_of_justice',
    category = 'service',
    category_order = 11,
    type = 'base',
    research_required = 'hall_of_law_and_justice',
    components = {service_user_work_render = true},
    costs = {iron_plates = 90, iron_parts = 80, glass = 100, ceramic = 80, furniture = 60},
    points = {manual = 140, intellectual = 180, creative = 140},
    w = 4,
    h = 4,
    work = {
        salary = 15,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    service = {
        price = 15,
        duration = 20,
        benefits = {happiness = 55},
        max_users = 6,
    },
}
