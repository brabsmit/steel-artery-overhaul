return {
    id = 'iron_cathedral',
    category = 'service',
    category_order = 9,
    type = 'base',
    research_required = 'cathedral',
    components = {service_user_work_render = true},
    costs = {iron_plates = 110, iron_parts = 90, glass = 160, ceramic = 100, furniture = 50},
    points = {manual = 180, intellectual = 140, creative = 200},
    w = 5,
    h = 5,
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
        price = 20,
        duration = 30,
        benefits = {happiness = 75, energy = 25},
        max_users = 10,
    },
}
