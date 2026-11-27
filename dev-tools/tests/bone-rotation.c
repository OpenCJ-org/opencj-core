/* Check production quaternion conversion against known rotations and rotation invariants. */
#include "dobj.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

void __cdecl ConvertQuatToMat(DObjAnimMat *matrix, vec3_t axes[3]);
static int failures;

qboolean Assert_MyHandler(const char *expression, const char *file, int line,
                          const char *functionName, const char *format, ...)
{
    fprintf(stderr, "Assertion: %s at %s:%d\n", expression, file, line);
    exit(4);
}

static int near(float actual, float expected)
{
    return fabsf(actual - expected) < 0.00001f;
}

static void check(const char *name, int passed)
{
    printf("%s: %s\n", passed ? "PASS" : "FAIL", name);
    failures += !passed;
}

static void checkRotationValue(const char *name, float actual, float expected)
{
    int passed = near(actual, expected);
    printf("%s: %s; expected %.6f, actual %.6f\n",
           passed ? "PASS" : "FAIL", name, expected, actual);
    failures += !passed;
}

static void verifyHalfTurn(int rotationAxis)
{
    DObjAnimMat matrix = {0};
    vec3_t axes[3];
    matrix.quat[rotationAxis] = 1;
    matrix.transWeight = 2;
    ConvertQuatToMat(&matrix, axes);
    for (int row = 0; row < 3; row++)
    {
        for (int column = 0; column < 3; column++)
        {
            float expected = 0;
            if (row == column)
            {
                expected = row == rotationAxis ? 1 : -1;
            }
            char label[100];
            snprintf(label, sizeof(label), "half-turn about axis %d matrix[%d][%d]",
                     rotationAxis, row, column);
            checkRotationValue(label, axes[row][column], expected);
        }
    }
}

int main(void)
{
    DObjAnimMat matrix = {0};
    vec3_t axes[3];
    matrix.quat[3] = 1;
    matrix.transWeight = 2;
    ConvertQuatToMat(&matrix, axes);
    check("identity rotation preserves each axis",
          near(axes[0][0], 1) && near(axes[1][1], 1) && near(axes[2][2], 1));
    for (int rotationAxis = 0; rotationAxis < 3; rotationAxis++)
    {
        verifyHalfTurn(rotationAxis);
    }
    // This unit quaternion is a non-axis-aligned 120-degree rotation.
    for (int component = 0; component < 4; component++)
    {
        matrix.quat[component] = 0.5f;
    }
    ConvertQuatToMat(&matrix, axes);
    for (int first = 0; first < 3; first++)
    {
        for (int second = first; second < 3; second++)
        {
            float dot = 0;
            for (int component = 0; component < 3; component++)
            {
                dot += axes[first][component] * axes[second][component];
            }
            char label[100];
            snprintf(label, sizeof(label), "general rotation dot product of axes %d and %d",
                     first, second);
            checkRotationValue(label, dot, first == second ? 1 : 0);
        }
    }
    return failures != 0;
}
