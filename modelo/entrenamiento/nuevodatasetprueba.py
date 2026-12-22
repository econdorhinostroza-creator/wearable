import numpy as np

# 1. Cargar las matrices extraídas
print("Cargando bioseñales y etiquetas reales...")
try:
    acc = np.load('acc.npy')
    bvp = np.load('bvp.npy')
    eda = np.load('eda.npy')
    y = np.load('y.npy')
    
    # 2. Imprimir las dimensiones para verificar la cantidad de datos
    print(f"Dimensiones de ACC: {acc.shape}")
    print(f"Dimensiones de BVP: {bvp.shape}")
    print(f"Dimensiones de EDA: {eda.shape}")
    print(f"Dimensiones de las Etiquetas (y): {y.shape}")
except FileNotFoundError as e:
    print(f"Error: No se encontró el archivo. Detalles: {e}")