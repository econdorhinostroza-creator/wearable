import numpy as np
import pandas as pd
from sklearn.model_selection import train_test_split
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, classification_report, confusion_matrix
from scipy.fft import fft
import joblib

print("1. Cargando las matrices de bioseñales originales...")
acc = np.load('acc.npy')
bvp = np.load('bvp.npy')
eda = np.load('eda.npy')
y = np.load('y.npy')

print("2. Extrayendo características (FFT y estadísticas)...")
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

print("3. Aplicando el balanceo (Undersampling)...")
df_crisis = df[df['Crisis'] == 1]
df_normal = df[df['Crisis'] == 0]

cantidad_crisis = len(df_crisis)
df_normal_reducido = df_normal.sample(n=cantidad_crisis, random_state=42)
df_balanceado = pd.concat([df_crisis, df_normal_reducido]).sample(frac=1, random_state=42).reset_index(drop=True)

X = df_balanceado.drop('Crisis', axis=1)
y = df_balanceado['Crisis']

# SEPARACIÓN ESTRICTA: 80% para entrenar, 20% guardado bajo llave para probar
X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.20, random_state=42)

print("4. Entrenando el modelo NUEVO usando ÚNICAMENTE el 80%...")
modelo_honesto = RandomForestClassifier(n_estimators=100, max_depth=12, random_state=42)
modelo_honesto.fit(X_train, y_train)

# Guardamos este modelo verdaderamente independiente
joblib.dump(modelo_honesto, 'modelo_epilepsia_honesto.pkl')

print("5. Evaluando con el 20% de prueba (Datos que la IA JAMÁS vio)...")
y_pred = modelo_honesto.predict(X_test)

precision_prueba = accuracy_score(y_test, y_pred)

print("="*60)
print(f"RESULTADO DE PRUEBA (20%) - Precisión: {precision_prueba * 100:.2f}%")
print("="*60)

print("\nReporte de Clasificación Médico:")
print(classification_report(y_test, y_pred, target_names=['Normal', 'Crisis']))

print("\nMatriz de Confusión:")
print(confusion_matrix(y_test, y_pred))