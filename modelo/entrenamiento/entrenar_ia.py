import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from scipy.fft import fft
import joblib # NUEVA LIBRERÍA: Sirve para exportar y guardar la IA

print("1. Cargando matrices de bioseñales (ACC, BVP, EDA)...")
acc = np.load('acc.npy')
bvp = np.load('bvp.npy')
eda = np.load('eda.npy')
y = np.load('y.npy')

print("2. Extracción de Características Avanzadas (Promedios y Energía)...")
def extraer_features(matriz, eje):
    media = np.mean(matriz, axis=eje)
    std = np.std(matriz, axis=eje)
    fft_vals = np.abs(fft(matriz, axis=eje))
    energia_max = np.max(fft_vals, axis=eje)
    return media, std, energia_max

acc_mean_raw, acc_std_raw, acc_eng_raw = extraer_features(acc, eje=1)
acc_mean = np.mean(acc_mean_raw, axis=1)
acc_std = np.mean(acc_std_raw, axis=1)
acc_eng = np.mean(acc_eng_raw, axis=1)

bvp_mean, bvp_std, bvp_eng = extraer_features(bvp, eje=1)
eda_mean, eda_std, eda_eng = extraer_features(eda, eje=1)

y_target = np.squeeze(y)

df = pd.DataFrame({
    'ACC_mean': acc_mean, 'ACC_std': acc_std, 'ACC_energia': acc_eng,
    'BVP_mean': bvp_mean, 'BVP_std': bvp_std, 'BVP_energia': bvp_eng,
    'EDA_mean': eda_mean, 'EDA_std': eda_std, 'EDA_energia': eda_eng,
    'Crisis': y_target
})

print("3. Balanceo Seguro (Undersampling)...")
df_crisis = df[df['Crisis'] == 1]
df_normal = df[df['Crisis'] == 0]

cantidad_crisis = len(df_crisis)
df_normal_reducido = df_normal.sample(n=cantidad_crisis, random_state=42)
df_balanceado = pd.concat([df_crisis, df_normal_reducido]).sample(frac=1, random_state=42).reset_index(drop=True)

X = df_balanceado.drop('Crisis', axis=1)
y = df_balanceado['Crisis']

print("4. Entrenando el Modelo Definitivo (100 árboles)...")
# Tu procesador Intel Core i5 12450HX hará este entrenamiento final.
# Gracias a que usamos 100 árboles, la RAM de 8GB no se congelará.
modelo_rf_final = RandomForestClassifier(n_estimators=100, max_depth=12, random_state=42)
modelo_rf_final.fit(X, y)

print("5. Exportando y guardando el modelo (.pkl)...")
# Aquí ocurre la magia: guardamos la IA en un archivo físico
joblib.dump(modelo_rf_final, 'modelo_epilepsia_rf_optimizado.pkl')

print("="*60)
print("¡ÉXITO! El modelo ha sido guardado físicamente en tu carpeta como:")
print("'modelo_epilepsia_rf_optimizado.pkl'")
print("="*60)