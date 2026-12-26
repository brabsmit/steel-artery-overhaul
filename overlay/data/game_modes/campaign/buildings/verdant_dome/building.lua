return {
    id = 'verdant_dome',
    category = 'farms',
    category_order = 6,
    type = 'base',
    research_required = 'verdant_dome',
    costs = {iron_plates = 80, iron_parts = 70, copper_parts = 40, glass = 180, ceramic = 60, furniture = 24},
    points = {manual = 140, intellectual = 180, creative = 120},
    w = 6,
    h = 4,
    work = {
        salary = 13,
        shifts = {
            {0, 8},
            {8, 16},
            {16, 24},
        },
        max_employees = 2,
    },
    production = {
        {
            key = 'botanical_harvest',
            icon = 'vegetables',
            points = {manual = 60, intellectual = 80, time = 240},
            costs = {water = 100, wastes = 20},
            products = {vegetables = 80, fruits = 80, herbs = 40},
        },
        {
            key = 'timber_grove',
            icon = 'logs',
            points = {manual = 80, intellectual = 60, time = 240},
            costs = {water = 120, wastes = 20},
            products = {logs = 120, grass = 60},
        },
    },
}
